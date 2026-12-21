class YearInReview::HumanEdits
  ITEM_TYPES = %w[MacroCluster BrandCluster].freeze
  DESCRIPTION = "(?n)^description:".freeze
  FIRST_DESCRIPTION = "(?n)^description:\n-( '')?$".freeze
  NAME_FIX = "(?n)^(manual_brand_name|manual_line_name|manual_ink_name|line_name_is_empty):".freeze
  COLOURS = "(?n)^ignored_colors:".freeze
  CATEGORIES = {
    "ink_descriptions" => ["MacroCluster", DESCRIPTION],
    "first_ink_descriptions" => ["MacroCluster", FIRST_DESCRIPTION],
    "brand_descriptions" => ["BrandCluster", DESCRIPTION],
    "first_brand_descriptions" => ["BrandCluster", FIRST_DESCRIPTION],
    "name_fixes" => ["MacroCluster", NAME_FIX],
    "colour_cleanups" => ["MacroCluster", COLOURS]
  }.freeze

  attr_accessor :from, :to, :user_ids

  def self.relation
    editor_id_as_text =
      Arel::Nodes::NamedFunction.new(
        "CAST",
        [Arel::Nodes::As.new(users_table[:id], Arel.sql("text"))]
      )
    join = versions_table.join(users_table).on(editor_id_as_text.eq(versions_table[:whodunnit]))

    PaperTrail::Version
      .joins(join.join_sources)
      .where(event: "update", item_type: ITEM_TYPES)
      .where(users_table[:spam].is_distinct_from(true))
  end

  def self.versions_table = PaperTrail::Version.arel_table

  def self.users_table = User.arel_table

  def initialize(from:, to:, user_ids: nil)
    self.from = from
    self.to = to
    self.user_ids = user_ids
  end

  def versions
    scope = self.class.relation.where(created_at: from...to)
    scope = scope.where(whodunnit: user_ids.map(&:to_s)) if user_ids
    scope
  end

  def counts_by_user
    editor_id = self.class.users_table[:id]
    item_counts = [distinct_items, *CATEGORIES.keys.map { |category| distinct_items(category) }]

    versions
      .group(editor_id)
      .pluck(editor_id, *item_counts)
      .to_h { |user_id, *counts| [user_id, ["all", *CATEGORIES.keys].zip(counts).to_h] }
  end

  def totals
    columns = ["all", *CATEGORIES.keys].flat_map { |key| total_columns(key) }
    values = versions.pluck(*columns).first

    ["all", *CATEGORIES.keys].each_with_index.to_h do |key, index|
      [key, %w[versions editors items].zip(values[index * 3, 3]).to_h]
    end
  end

  private

  def total_columns(key)
    category = key == "all" ? nil : key
    [
      with_filter(Arel::Nodes::Count.new([Arel.star]), category),
      with_filter(Arel::Nodes::Count.new([self.class.users_table[:id]], true), category),
      distinct_items(category)
    ]
  end

  def distinct_items(category = nil)
    item =
      Arel::Nodes::NamedFunction.new(
        "ROW",
        [self.class.versions_table[:item_type], self.class.versions_table[:item_id]]
      )
    with_filter(Arel::Nodes::Count.new([item], true), category)
  end

  def with_filter(aggregate, category)
    return aggregate unless category

    item_type, pattern = CATEGORIES.fetch(category)
    versions_table = self.class.versions_table
    aggregate.filter(
      versions_table[:item_type].eq(item_type).and(
        versions_table[:object_changes].matches_regexp(pattern)
      )
    )
  end
end
