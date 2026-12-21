class YearInReview::UpdateShare
  OPTIONS = %w[pen name].freeze
  TOKEN_LENGTH = 24

  def initialize(recap, params)
    self.recap = recap
    self.params = params.to_h.stringify_keys
  end

  def perform
    recap.share_options = recap.share_options.to_h.merge(option_changes)
    change_publishing if params.key?("published")
    return false unless recap.save

    if recap.saved_change_to_share_token? || recap.saved_change_to_share_options?
      refresh_share_images
    end
    true
  end

  private

  attr_accessor :recap, :params

  def option_changes
    OPTIONS.filter_map { |key| [key, boolean(params[key])] if params.key?(key) }.to_h
  end

  def change_publishing
    if boolean(params["published"])
      return if recap.share_token

      recap.share_token = SecureRandom.base58(TOKEN_LENGTH)
      recap.published_at = Time.current
    else
      recap.share_token = nil
      recap.published_at = nil
    end
  end

  def refresh_share_images
    unless recap.share_token || recap.saved_change_to_share_token? || recap.share_images.present?
      return
    end

    RefreshYearInReviewShareImages.perform_async(recap.id)
  end

  def boolean(value)
    ActiveModel::Type::Boolean.new.cast(value) == true
  end
end
