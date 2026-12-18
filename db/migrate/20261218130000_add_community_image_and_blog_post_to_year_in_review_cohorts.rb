class AddCommunityImageAndBlogPostToYearInReviewCohorts < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def up
    add_column :year_in_review_cohorts, :community_image_url, :text
    add_reference :year_in_review_cohorts,
                  :blog_post,
                  index: {
                    unique: true,
                    algorithm: :concurrently
                  },
                  foreign_key: {
                    validate: false
                  }
    validate_foreign_key :year_in_review_cohorts, :blog_posts
  end

  def down
    remove_reference :year_in_review_cohorts, :blog_post, index: true, foreign_key: true
    remove_column :year_in_review_cohorts, :community_image_url
  end
end
