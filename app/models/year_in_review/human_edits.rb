class YearInReview::HumanEdits
  ITEM_TYPES = %w[MacroCluster BrandCluster].freeze
  DESCRIPTION = "(?n)^description:".freeze
  FIRST_DESCRIPTION = "(?n)^description:\n-( '')?$".freeze
  DESCRIPTION_REMOVED = "(?n)^description:\n(?:(?:[- ].*)?\n)*?-( '')?\n(?![- ])".freeze
  NAME_FIELDS = [*MacroCluster::MANUAL_NAME_FIELDS, :line_name_is_empty].freeze
  NAME_FIX = "(?n)^(#{NAME_FIELDS.join("|")}):".freeze
  COLOURS = "(?n)^ignored_colors:".freeze
  CATEGORIES = {
    "ink_descriptions" => ["MacroCluster", DESCRIPTION, DESCRIPTION_REMOVED],
    "first_ink_descriptions" => ["MacroCluster", FIRST_DESCRIPTION, DESCRIPTION_REMOVED],
    "brand_descriptions" => ["BrandCluster", DESCRIPTION, DESCRIPTION_REMOVED],
    "first_brand_descriptions" => ["BrandCluster", FIRST_DESCRIPTION, DESCRIPTION_REMOVED],
    "name_fixes" => ["MacroCluster", NAME_FIX],
    "colour_cleanups" => ["MacroCluster", COLOURS]
  }.freeze
  KEYS = ["all", *CATEGORIES.keys].freeze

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
    item_counts = KEYS.map { |key| distinct_items(key) }

    versions
      .group(editor_id)
      .pluck(editor_id, *item_counts)
      .to_h { |user_id, *counts| [user_id, KEYS.zip(counts).to_h] }
  end

  def totals
    columns = KEYS.flat_map { |key| total_columns(key) }
    values = versions.pluck(*columns).first

    KEYS.each_with_index.to_h do |key, index|
      [key, %w[versions editors items].zip(values[index * 3, 3]).to_h]
    end
  end

  private

  def total_columns(key)
    [
      with_filter(Arel::Nodes::Count.new([Arel.star]), key),
      with_filter(Arel::Nodes::Count.new([self.class.users_table[:id]], true), key),
      distinct_items(key)
    ]
  end

  def distinct_items(key)
    item =
      Arel::Nodes::NamedFunction.new(
        "ROW",
        [self.class.versions_table[:item_type], self.class.versions_table[:item_id]]
      )
    with_filter(Arel::Nodes::Count.new([item], true), key)
  end

  def with_filter(aggregate, key)
    return aggregate if key == "all"

    item_type, pattern, excluded_pattern = CATEGORIES.fetch(key)
    changes = self.class.versions_table[:object_changes]
    condition =
      self.class.versions_table[:item_type].eq(item_type).and(changes.matches_regexp(pattern))
    condition = condition.and(changes.does_not_match_regexp(excluded_pattern)) if excluded_pattern
    aggregate.filter(condition)
  end
end
