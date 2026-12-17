class CreateYearInReviews < ActiveRecord::Migration[8.1]
  def change
    create_table :year_in_review_cohorts do |t|
      t.integer :year, null: false
      t.datetime :generated_at, null: false
      t.date :cutoff_on, null: false
      t.datetime :released_at
      t.jsonb :rules, null: false, default: {}
      t.jsonb :distributions, null: false, default: {}
      t.jsonb :community, null: false, default: {}
      t.integer :user_count, null: false, default: 0
      t.timestamps

      t.index :year, unique: true
    end

    create_table :year_in_reviews do |t|
      t.references :user, null: false, foreign_key: true, index: false
      t.references :year_in_review_cohort, null: false, foreign_key: true
      t.integer :year, null: false
      t.string :profile
      t.jsonb :data, null: false, default: {}
      t.jsonb :share_data, null: false, default: {}
      t.jsonb :share_options, null: false, default: { pen: true, name: false }
      t.string :share_token
      t.datetime :published_at
      t.datetime :generated_at, null: false
      t.timestamps

      t.index %i[user_id year], unique: true
      t.index :share_token, unique: true
    end
  end
end
