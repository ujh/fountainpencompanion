class GenerateYearInReviews
  include Sidekiq::Worker

  sidekiq_options queue: "low", retry: 0

  BATCH_SIZE = 1000

  def perform(year)
    build = YearInReview::BuildCohort.new(year:)
    cohort = build.perform
    user_ids = build.user_ids
    YearInReview.where(year:).where.not(user_id: user_ids).delete_with_share_images
    user_ids.each_slice(BATCH_SIZE) do |batch|
      Sidekiq::Client.push_bulk(
        "class" => GenerateYearInReviewForUser,
        "args" => batch.map { |user_id| [cohort.id, user_id] }
      )
    end
  end
end
