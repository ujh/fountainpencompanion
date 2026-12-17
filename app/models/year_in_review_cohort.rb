class YearInReviewCohort < ApplicationRecord
  has_many :year_in_reviews, dependent: :delete_all, inverse_of: :cohort

  validates :year, presence: true, uniqueness: true, numericality: { only_integer: true }
  validates :generated_at, presence: true
  validates :cutoff_on, presence: true

  scope :released, -> { where.not(released_at: nil) }

  def released?
    released_at.present?
  end
end
