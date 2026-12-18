require "rails_helper"

describe YearInReview::Announce do
  include YearInReviewCommunityData

  let(:s3) do
    Aws::S3::Client.new(stub_responses: true, request_checksum_calculation: "when_required")
  end
  let(:cohort) { create(:year_in_review_cohort, :released, year: 2026, community: community_data) }

  before { allow(SpacesUpload).to receive(:default_client).and_return(s3) }

  def uploads
    s3.api_requests.map { |request| request[:params] }
  end

  it "uploads the community card once and keeps its URL" do
    described_class.new(cohort).perform

    upload = uploads.sole
    png = YearInReview::CommunityCard.new(cohort).png
    key = "year-in-review/2026/community-#{Digest::SHA256.hexdigest(png).first(16)}.png"
    expect(upload).to include(
      bucket: "fpc",
      key:,
      body: png,
      acl: "public-read",
      content_type: "image/png"
    )
    expect(cohort.reload.community_image_url).to eq(
      "https://fpc.nyc3.cdn.digitaloceanspaces.com/#{key}"
    )
  end

  it "publishes one blog post with the community card first and keeps it on the cohort" do
    described_class.new(cohort).perform

    blog_post = cohort.reload.blog_post
    expect(blog_post).to be_published
    expect(blog_post.title).to eq("FPC 2026 in ink: the community's Year in Review")
    expect(blog_post.first_image).to eq(cohort.community_image_url)
    expect(blog_post.body).to eq(
      YearInReview::Announcement.new(cohort, image_url: cohort.community_image_url).body
    )
    expect(AfterBlogPostPublished.jobs.map { |job| job["args"] }).to eq([[blog_post.id]])
    expect(cohort).to be_announced
  end

  it "does it all once, however often it runs" do
    3.times { described_class.new(YearInReviewCohort.find(cohort.id)).perform }

    expect(uploads.size).to eq(1)
    expect(BlogPost.count).to eq(1)
    expect(AfterBlogPostPublished.jobs.size).to eq(1)
  end

  it "keeps a stored image and post instead of making new ones" do
    blog_post = create(:blog_post, title: "Edited by the owner", published_at: Time.utc(2027, 1, 3))
    cohort.update!(community_image_url: "https://example.com/kept.png", blog_post:)

    described_class.new(cohort).perform

    expect(uploads).to be_empty
    expect(BlogPost.sole).to eq(blog_post)
    expect(blog_post.reload).to have_attributes(
      title: "Edited by the owner",
      published_at: Time.utc(2027, 1, 3)
    )
    expect(AfterBlogPostPublished.jobs).to be_empty
  end

  it "publishes the post it created before when publishing failed" do
    allow(PublishBlogPost).to receive(:new).and_raise(Redis::CannotConnectError)

    expect { described_class.new(cohort).perform }.to raise_error(Redis::CannotConnectError)
    unpublished = cohort.reload.blog_post
    expect(unpublished).not_to be_published

    allow(PublishBlogPost).to receive(:new).and_call_original
    described_class.new(YearInReviewCohort.find(cohort.id)).perform

    expect(BlogPost.sole).to eq(unpublished)
    expect(unpublished.reload).to be_published
    expect(uploads.size).to eq(1)
  end

  it "is not announced while members cannot be told, and tells them on the next run" do
    allow(AfterBlogPostPublished).to receive(:perform_async).and_raise(
      RedisClient::CannotConnectError
    )

    expect { described_class.new(cohort).perform }.to raise_error(RedisClient::CannotConnectError)
    expect(cohort.reload).not_to be_announced

    allow(AfterBlogPostPublished).to receive(:perform_async).and_call_original
    described_class.new(YearInReviewCohort.find(cohort.id)).perform

    expect(cohort.reload).to be_announced
    expect(AfterBlogPostPublished.jobs.map { |job| job["args"] }).to eq([[cohort.blog_post_id]])
  end

  it "creates neither post nor image when the upload fails, and tries again next time" do
    s3.stub_responses(:put_object, ["ServiceUnavailable", {}])

    expect { described_class.new(cohort).perform }.to raise_error(
      Aws::S3::Errors::ServiceUnavailable
    )
    expect(cohort.reload).to have_attributes(community_image_url: nil, blog_post: nil)
    expect(BlogPost.count).to eq(0)

    described_class.new(cohort).perform

    expect(cohort.reload.blog_post).to be_published
  end

  it "leaves a cohort that is not released alone" do
    cohort.update!(released_at: nil)

    expect(described_class.new(cohort).perform).to be(false)

    expect(uploads).to be_empty
    expect(BlogPost.count).to eq(0)
  end

  it "creates one post when another run created it after this one read the cohort" do
    stale = YearInReviewCohort.find(cohort.id)
    described_class.new(cohort).perform

    described_class.new(stale).perform

    expect(BlogPost.count).to eq(1)
    expect(stale.blog_post).to eq(cohort.reload.blog_post)
  end
end
