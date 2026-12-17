class GenerateYearInReviews
  include Sidekiq::Worker

  sidekiq_options queue: "low", retry: 0

  BATCH_SIZE = 1000

  def perform(year, cutoff_on = nil)
    build = YearInReview::BuildCohort.new(year:, cutoff_on: cutoff_date(cutoff_on))
    cohort = build.perform
    user_ids = build.user_ids
    YearInReview.where(year:).where.not(user_id: user_ids).delete_all
    user_ids.each_slice(BATCH_SIZE) do |batch|
      Sidekiq::Client.push_bulk(
        "class" => GenerateYearInReviewForUser,
        "args" => batch.map { |user_id| [cohort.id, user_id] }
      )
    end
  end

  private

  def cutoff_date(cutoff_on)
    cutoff_on ? Date.iso8601(cutoff_on) : Time.now.utc.to_date
  end
end
