class DeleteSpacesObjects
  include Sidekiq::Worker

  sidekiq_options queue: "low"

  def perform(keys)
    SpacesDelete.new(keys:).perform
  end
end
