class GenerateYearInReviewForUser
  include Sidekiq::Worker

  sidekiq_options queue: "low"

  def perform(cohort_id, user_id)
    cohort = YearInReviewCohort.find_by(id: cohort_id)
    return unless cohort

    user = User.find_by(id: user_id)
    build(user, cohort) if user
    cohort.member_generated(user_id)
  end

  private

  def build(user, cohort)
    recap = YearInReview::Build.new(user:, cohort:).perform
    if recap
      RefreshYearInReviewShareImages.perform_async(recap.id) if recap.share_token
    else
      YearInReview.where(user:, year: cohort.year).delete_with_share_images
    end
  end
end
