class YearInReview::StoreShareImages
  RUN = "run".freeze

  attr_accessor :recap, :stored

  def initialize(recap)
    self.recap = recap
    self.stored = recap.share_images.to_h
  end

  def perform
    images = recap.publicly_shared? ? render : {}
    return true if images.empty? && stored.empty?

    images[RUN] = SecureRandom.hex(8) if images.any?
    if replace(images)
      delete(keys(stored) - keys(images))
      true
    else
      current = YearInReview.where(id: recap.id).pick(:share_images)
      delete(keys(images) - keys(stored) - keys(current))
      false
    end
  end

  private

  def render
    share = YearInReview::ShareCard.new(recap)
    avatar = YearInReview::ShareAvatar.new(recap.user).data_uri if share.avatar?
    YearInReview::ShareImage::SIZES.keys.to_h do |size|
      [size, store(YearInReview::ShareImage.new(share, size:, avatar:))]
    end
  end

  def store(image)
    key = image.key
    previous = stored[image.size]
    return previous if previous.is_a?(Hash) && previous["key"] == key

    body = image.png
    url =
      SpacesUpload.new(key:, body:, content_type: YearInReview::ShareImage::CONTENT_TYPE).perform
    { "key" => key, "url" => url }
  end

  def replace(images)
    scope =
      YearInReview.where(id: recap.id).where("share_images = CAST(? AS jsonb)", stored.to_json)
    scope = scope.where(share_token: recap.share_token).owner_listed if images.any?
    scope.update_all(share_images: images, updated_at: Time.current) == 1
  end

  def keys(images)
    YearInReview.stored_share_image_keys(images)
  end

  def delete(keys)
    DeleteSpacesObjects.perform_async(keys) if keys.any?
  end
end
