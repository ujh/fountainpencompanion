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

  private

  def year_matches_cohort
    return if cohort.nil? || cohort.year == year

    errors.add(:year, "must match the cohort's year")
  end
end
