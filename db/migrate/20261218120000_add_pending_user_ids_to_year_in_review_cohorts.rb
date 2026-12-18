class AddPendingUserIdsToYearInReviewCohorts < ActiveRecord::Migration[8.1]
  def change
    add_column :year_in_review_cohorts,
               :pending_user_ids,
               :bigint,
               array: true,
               null: false,
               default: []
  end
end
