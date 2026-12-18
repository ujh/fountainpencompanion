class PublishBlogPost
  attr_accessor :blog_post

  def initialize(blog_post)
    self.blog_post = blog_post
  end

  def perform
    now = Time.current
    published =
      BlogPost.where(id: blog_post.id, published_at: nil).update_all(
        published_at: now,
        updated_at: now
      )
    blog_post.reload
    return false if published.zero?

    AfterBlogPostPublished.perform_async(blog_post.id)
    true
  end
end
