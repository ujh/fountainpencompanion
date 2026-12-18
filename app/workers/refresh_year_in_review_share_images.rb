class RefreshYearInReviewShareImages
  include Sidekiq::Worker

  sidekiq_options queue: "low"

  def perform(recap_id)
    recap = YearInReview.includes(:user, :cohort).find_by(id: recap_id)
    return unless recap

    self.class.perform_async(recap_id) unless YearInReview::StoreShareImages.new(recap).perform
  end
end
