require "rails_helper"

describe PublishBlogPost do
  include ActiveSupport::Testing::TimeHelpers

  it "publishes the post now and tells every member about it" do
    blog_post = create(:blog_post)

    published = travel_to(Time.utc(2027, 1, 2, 5)) { described_class.new(blog_post).perform }

    expect(published).to be(true)
    expect(blog_post.published_at).to eq(Time.utc(2027, 1, 2, 5))
    expect(blog_post.reload.published_at).to eq(Time.utc(2027, 1, 2, 5))
    expect(AfterBlogPostPublished.jobs.map { |job| job["args"] }).to eq([[blog_post.id]])
  end

  it "leaves a published post alone, so members are told only once" do
    blog_post = create(:blog_post, published_at: Time.utc(2027, 1, 2, 5))

    published = travel_to(Time.utc(2027, 1, 3)) { described_class.new(blog_post).perform }

    expect(published).to be(false)
    expect(blog_post.reload.published_at).to eq(Time.utc(2027, 1, 2, 5))
    expect(AfterBlogPostPublished.jobs).to be_empty
  end

  it "publishes once when another copy of the post published it in the meantime" do
    blog_post = create(:blog_post)
    stale = BlogPost.find(blog_post.id)
    described_class.new(blog_post).perform

    expect(described_class.new(stale).perform).to be(false)
    expect(stale).to be_published
    expect(AfterBlogPostPublished.jobs.size).to eq(1)
  end

  it "leaves the post unpublished when it cannot tell members, so publishing it again tells them" do
    blog_post = create(:blog_post)
    allow(AfterBlogPostPublished).to receive(:perform_async).and_raise(
      RedisClient::CannotConnectError
    )

    expect { described_class.new(blog_post).perform }.to raise_error(
      RedisClient::CannotConnectError
    )
    expect(blog_post.reload.published_at).to be_nil

    allow(AfterBlogPostPublished).to receive(:perform_async).and_call_original
    expect(described_class.new(blog_post).perform).to be(true)
    expect(AfterBlogPostPublished.jobs.map { |job| job["args"] }).to eq([[blog_post.id]])
  end
end
