class YearInReview::UpdateShare
  TOKEN_LENGTH = 24

  def initialize(recap, params)
    self.recap = recap
    self.params = params.to_h.stringify_keys
  end

  def perform
    change_publishing if params.key?("published")
    return false unless recap.save

    RefreshYearInReviewShareImages.perform_async(recap.id) if recap.saved_change_to_share_token?
    true
  end

  private

  attr_accessor :recap, :params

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

  def boolean(value)
    ActiveModel::Type::Boolean.new.cast(value) == true
  end
end
