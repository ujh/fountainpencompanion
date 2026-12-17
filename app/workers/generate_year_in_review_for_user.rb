class GenerateYearInReviewForUser
  include Sidekiq::Worker

  sidekiq_options queue: "low"

  def perform(cohort_id, user_id)
    cohort = YearInReviewCohort.find_by(id: cohort_id)
    user = User.find_by(id: user_id)
    return unless cohort && user

    recap = YearInReview::Build.new(user:, cohort:).perform
    YearInReview.where(user:, year: cohort.year).delete_all unless recap
  end
end
