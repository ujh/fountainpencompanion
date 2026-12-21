class PublishBlogPost
  attr_accessor :blog_post

  def initialize(blog_post)
    self.blog_post = blog_post
  end

  def perform
    published =
      BlogPost.transaction do
        next false unless mark_published

        AfterBlogPostPublished.perform_async(blog_post.id)
        true
      end
    blog_post.reload
    published
  end

  private

  def mark_published
    now = Time.current
    BlogPost.where(id: blog_post.id, published_at: nil).update_all(
      published_at: now,
      updated_at: now
    ) == 1
  end
end
