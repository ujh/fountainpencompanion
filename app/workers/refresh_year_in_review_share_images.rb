class RefreshYearInReviewShareImages
  include Sidekiq::Worker

  MAX_ATTEMPTS = 5

  sidekiq_options queue: "low"

  def perform(recap_id, attempt = 1)
    recap = YearInReview.includes(:user, :cohort).find_by(id: recap_id)
    return unless recap
    return if YearInReview::StoreShareImages.new(recap).perform

    if attempt < MAX_ATTEMPTS
      self.class.perform_async(recap_id, attempt + 1)
    else
      notify_gave_up(recap_id)
    end
  end

  private

  def notify_gave_up(recap_id)
    Honeybadger.notify(
      "Year in Review share images not stored after #{MAX_ATTEMPTS} attempts",
      error_class: "YearInReviewShareImagesNotStored",
      fingerprint: "year_in_review_share_images_not_stored",
      context: {
        recap_id:
      }
    )
  end
end
