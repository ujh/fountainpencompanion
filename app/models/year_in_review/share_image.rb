class YearInReview::ShareImage
  SIZES = {
    "landscape" => {
      template: "shared_year_in_reviews/landscape",
      width: 1200,
      height: 630
    },
    "story" => {
      template: "shared_year_in_reviews/story",
      width: 1080,
      height: 1920
    }
  }.freeze
  FOLDER = "year-in-review".freeze
  CONTENT_TYPE = "image/png".freeze
  MAX_AGE = 5.minutes.to_i

  attr_accessor :share, :size, :avatar

  def self.size_for(name)
    SIZES.key?(name) ? name : "landscape"
  end

  def self.filename(year, size)
    ["fpc", year, (size if size != "landscape")].compact.join("-") + ".png"
  end

  def initialize(share, size:, avatar: nil)
    self.share = share
    self.size = size
    self.avatar = avatar
  end

  def svg
    @svg ||=
      ApplicationController.render(
        template: SIZES.fetch(size)[:template],
        formats: [:svg],
        layout: false,
        assigns: {
          share:,
          avatar:
        }
      )
  end

  def png
    require "vips"
    Vips::Image.svgload_buffer(svg).pngsave_buffer
  end

  def digest
    Digest::SHA256.hexdigest(svg).first(16)
  end

  def preview_digest
    avatar ? self.class.new(share, size:).digest : digest
  end

  def key(run)
    "#{key_prefix}#{run}.png"
  end

  def key_prefix
    "#{FOLDER}/#{share.year}/share/#{share.recap.share_token}-#{size}-#{digest}-"
  end
end
