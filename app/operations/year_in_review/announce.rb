class YearInReview::Announce
  IMAGE_FOLDER = "year-in-review".freeze

  attr_accessor :cohort

  def initialize(cohort)
    self.cohort = cohort
  end

  def perform
    return false unless cohort.released?

    store_community_image if cohort.community_image_url.blank?
    created = cohort.with_lock { create_blog_post unless cohort.blog_post }
    AdminMailer.year_in_review_blog_post(cohort).deliver_later if created
    true
  end

  private

  def store_community_image
    png = YearInReview::CommunityCard.new(cohort).png
    key = "#{IMAGE_FOLDER}/#{cohort.year}/community-#{Digest::SHA256.hexdigest(png).first(16)}.png"
    url = SpacesUpload.new(key:, body: png, content_type: "image/png").perform
    cohort.update!(community_image_url: url)
  end

  def create_blog_post
    announcement = YearInReview::Announcement.new(cohort, image_url: cohort.community_image_url)
    blog_post = BlogPost.create!(title: announcement.title, body: announcement.body)
    cohort.update!(blog_post:)
    blog_post
  end
end
