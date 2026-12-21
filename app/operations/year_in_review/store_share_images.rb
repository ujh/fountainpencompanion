class YearInReview::StoreShareImages
  RUN = "run".freeze

  attr_accessor :recap, :stored, :run, :uploaded

  def initialize(recap)
    self.recap = recap
    self.stored = recap.share_images.to_h
    self.run = SecureRandom.hex(8)
    self.uploaded = []
  end

  def perform
    images, replaced = render_and_replace
    delete(replaced ? keys(stored) - keys(images) : uploaded)
    replaced
  end

  private

  def render_and_replace
    finished = false
    images = recap.publicly_shared? ? render : {}
    replaced = (images.empty? && stored.empty?) || replace(images)
    finished = true
    [images, replaced]
  ensure
    delete(uploaded) unless finished
  end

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
    if previous.is_a?(Hash) && previous["key"].to_s.start_with?(image.key_prefix)
      return previous.merge("preview" => image.preview_digest)
    end

    key = image.key(run)
    uploaded << key
    url =
      SpacesUpload.new(
        key:,
        body: image.png,
        content_type: YearInReview::ShareImage::CONTENT_TYPE,
        max_age: YearInReview::ShareImage::MAX_AGE
      ).perform
    { "key" => key, "url" => url, "preview" => image.preview_digest }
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
