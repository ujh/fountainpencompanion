require "rails_helper"

describe AfterBlogPostPublishedForUser do
  let(:user) { create(:user) }
  let(:blog_post) { create(:blog_post, published_at: 1.day.ago) }

  it "gives the member an unread status for the post" do
    described_class.new.perform(blog_post.id, user.id)

    expect(user.unread.map(&:blog_post)).to eq([blog_post])
  end

  it "gives the member one status however often it runs for the same post" do
    2.times { described_class.new.perform(blog_post.id, user.id) }

    expect(user.reading_statuses.where(blog_post:).count).to eq(1)
  end

  it "keeps a status the member already read" do
    user.reading_statuses.create!(blog_post:, read: true)

    described_class.new.perform(blog_post.id, user.id)

    expect(user.reading_statuses.sole).to have_attributes(read: true)
    expect(user.unread).to be_empty
  end
end
