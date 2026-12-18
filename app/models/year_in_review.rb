class YearInReview < ApplicationRecord
  belongs_to :user
  belongs_to :cohort,
             class_name: "YearInReviewCohort",
             foreign_key: :year_in_review_cohort_id,
             inverse_of: :year_in_reviews

  validates :year, presence: true, uniqueness: { scope: :user_id }
  validates :generated_at, presence: true
  validates :share_token, uniqueness: true, allow_nil: true
  validate :year_matches_cohort

  scope :released, -> { joins(:cohort).merge(YearInReviewCohort.released) }

  def self.visible_to(viewer)
    viewer&.admin? ? all : released
  end

  def self.find_shared!(token)
    eager_load(:cohort, :user).find_by!(share_token: token.to_s)
  end

  def self.samples(per_profile:)
    position =
      Arel::Nodes::Over.new(
        Arel::Nodes::NamedFunction.new("row_number", []),
        Arel::Nodes::Window
          .new
          .partition(arel_table[:year_in_review_cohort_id], arel_table[:profile])
          .order(arel_table[:user_id])
      )
    ranked = select(:id, :year_in_review_cohort_id, :profile, :user_id, position.as("position"))
    from(ranked, table_name).where(Arel::Table.new(table_name)[:position].lteq(per_profile)).order(
      :year_in_review_cohort_id,
      :profile,
      :user_id
    )
  end

  def shared_with?(viewer)
    share_token.present? && owner_listed? && cohort.visible_to?(viewer)
  end

  private

  def owner_listed?
    !user.spam? && !user.bot? && user.deletion_requested_at.nil?
  end

  def year_matches_cohort
    return if cohort.nil? || cohort.year == year

    errors.add(:year, "must match the cohort's year")
  end
end
