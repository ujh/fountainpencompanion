FactoryBot.define do
  factory :year_in_review_cohort do
    sequence(:year, 2000)
    generated_at { Time.utc(year + 1, 1, 5) }
    cutoff_on { Date.new(year + 1) }

    trait :released do
      released_at { Time.utc(year + 1, 1, 6) }
    end
  end
end
