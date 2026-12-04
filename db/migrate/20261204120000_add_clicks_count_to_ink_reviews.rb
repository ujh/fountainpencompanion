class AddClicksCountToInkReviews < ActiveRecord::Migration[8.1]
  def change
    add_column :ink_reviews, :clicks_count, :integer, null: false, default: 0
  end
end
