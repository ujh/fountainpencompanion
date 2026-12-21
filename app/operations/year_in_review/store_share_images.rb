class YearInReview::StoreShareImages
  RUN = "run".freeze

  attr_accessor :recap, :stored, :run

  def initialize(recap)
    self.recap = recap
    self.stored = recap.share_images.to_h
    self.run = SecureRandom.hex(8)
  end

  def perform
    images = recap.publicly_shared? ? render : {}
    return true if images.empty? && stored.empty?

    if replace(images)
      delete(keys(stored) - keys(images))
      true
    else
      delete(keys(images) - keys(stored))
      false
    end
  end

  private

  def render
    share = YearInReview::ShareCard.new(recap)
    avatar = YearInReview::ShareAvatar.new(recap.user).data_uri if share.avatar?
    images =
      YearInReview::ShareImage::SIZES.keys.to_h do |size|
        [size, store(YearInReview::ShareImage.new(share, size:, avatar:))]
      end
    images.merge(RUN => run)
  end

  def store(image)
    previous = stored[image.size]
    return previous if previous.is_a?(Hash) && previous["key"].to_s.start_with?(image.key_prefix)

    key = image.key(run)
    url =
      SpacesUpload.new(
        key:,
        body: image.png,
        content_type: YearInReview::ShareImage::CONTENT_TYPE
      ).perform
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
