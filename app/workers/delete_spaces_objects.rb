class DeleteSpacesObjects
  include Sidekiq::Worker

  sidekiq_options queue: "low"

  def perform(keys)
    SpacesDelete.new(keys: keys - YearInReview.stored_share_image_keys_among(keys)).perform
  end
end
