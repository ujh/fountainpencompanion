class YearInReviewCohort < ApplicationRecord
  RANKING_BUCKETS = [1, 5, 10, 25, 50].freeze
  LINKS = {
    "macro_cluster_id" => "MacroCluster",
    "brand_cluster_id" => "BrandCluster",
    "pens_model_id" => "Pens::Model"
  }.freeze

  has_many :year_in_reviews, dependent: :delete_all, inverse_of: :cohort
  belongs_to :blog_post, optional: true

  before_destroy :remember_share_image_keys, prepend: true
  after_destroy_commit :delete_share_images

  validates :year, presence: true, uniqueness: true, numericality: { only_integer: true }
  validates :generated_at, presence: true
  validates :cutoff_on, presence: true

  scope :released, -> { where.not(released_at: nil) }

  def released?
    released_at.present?
  end

  def visible_to?(user)
    released? || user&.admin? || false
  end

  def release!
    now = Time.now.utc
    released = self.class.where(id:, released_at: nil).update_all(released_at: now, updated_at: now)
    reload
    released == 1
  end

  def announced?
    released? && blog_post&.published? || false
  end

  def whole_year?
    cutoff_on >= Date.new(year + 1)
  end

  def generation_finished?
    pending_user_ids.empty?
  end

  def member_generated(user_id)
    pending = self.class.arel_table[:pending_user_ids]
    self
      .class
      .where(id:)
      .update_all(
        pending_user_ids:
          Arel::Nodes::NamedFunction.new(
            "array_remove",
            [pending, Arel::Nodes.build_quoted(Integer(user_id))]
          )
      )
  end

  def top_share(metric, value)
    share = exact_top_share(metric, value)
    share&.to_f
  end

  def ranking_bucket(metric, value)
    share = exact_top_share(metric, value)
    return if share.nil?

    RANKING_BUCKETS.find { |bucket| share <= Rational(bucket, 100) }
  end

  def existing_link_ids
    ids = LINKS.keys.index_with { Set.new }
    collect_link_ids(community, ids)
    selects =
      LINKS.filter_map do |key, model_name|
        next if ids[key].empty?

        model = model_name.constantize
        model
          .where(id: ids[key].to_a)
          .select(Arel::Nodes.build_quoted(key).as("link"), model.arel_table[:id])
          .arel
      end
    return ids if selects.empty?

    found = LINKS.keys.index_with { Set.new }
    self.class.connection.select_rows(union_of(selects)).each { |key, id| found[key] << id }
    found
  end

  private

  attr_accessor :share_image_keys

  def remember_share_image_keys
    self.share_image_keys = year_in_reviews.share_image_keys
  end

  def delete_share_images
    DeleteSpacesObjects.perform_async(share_image_keys) if share_image_keys.present?
  end

  def exact_top_share(metric, value)
    return if value.nil? || value <= 0

    distribution = distributions[metric.to_s]
    return if distribution.nil? || distribution["n"].to_i.zero?

    at_least = distribution["hist"].sum { |bucket_value, count| bucket_value >= value ? count : 0 }
    Rational(at_least, distribution["n"])
  end

  def collect_link_ids(value, ids)
    case value
    when Hash
      value.each do |key, child|
        LINKS.key?(key) && child ? ids[key] << child : collect_link_ids(child, ids)
      end
    when Array
      value.each { |child| collect_link_ids(child, ids) }
    end
  end

  def union_of(selects)
    union = selects.reduce { |left, right| Arel::Nodes::UnionAll.new(left, right) }
    Arel::SelectManager
      .new
      .project(Arel.star)
      .from(Arel::Nodes::TableAlias.new(Arel::Nodes::Grouping.new(union), "links"))
  end
end
