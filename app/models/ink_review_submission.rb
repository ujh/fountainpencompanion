class InkReviewSubmission < ApplicationRecord
  belongs_to :macro_cluster
  belongs_to :user
  belongs_to :ink_review, optional: true

  validates :url, presence: true
  validates :url, uniqueness: { scope: %i[user_id macro_cluster_id], case_sensitive: false }
  validate :url_not_instagram

  EXPLANATION_KEY_ADDED_AT = Time.utc(2025, 5, 24, 15, 2, 8)

  scope :unassigned, -> { where(ink_review: nil) }
  scope :automatic, -> { where(automatic_condition) }
  scope :by_people, -> { where.not(automatic_condition) }

  def self.automatic_condition
    has_explanation =
      Arel::Nodes::NamedFunction.new(
        "jsonb_exists",
        [arel_table[:extra_data], Arel::Nodes.build_quoted("explanation")]
      )
    keyed = Arel::Nodes::NamedFunction.new("COALESCE", [has_explanation, Arel::Nodes::False.new])
    by_admin_before_key =
      arel_table[:user_id].in(User.where(admin: true).select(:id).arel).and(
        arel_table[:created_at].lt(EXPLANATION_KEY_ADDED_AT)
      )

    keyed.or(by_admin_before_key)
  end

  private

  def url_not_instagram
    return if url.blank?

    host = URI.parse(url).host&.downcase
    return unless host == "instagram.com" || host&.end_with?(".instagram.com")

    errors.add(
      :url,
      "Instagram URLs are not supported as image previews do not work for Instagram posts"
    )
  rescue URI::InvalidURIError
    # Let other validations handle invalid URIs
  end
end
