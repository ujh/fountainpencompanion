class AddShareImagesToYearInReviews < ActiveRecord::Migration[8.1]
  def change
    add_column :year_in_reviews, :share_images, :jsonb, null: false, default: {}
  end
end
