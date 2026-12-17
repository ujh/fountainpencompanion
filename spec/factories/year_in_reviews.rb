FactoryBot.define do
  factory :year_in_review do
    user
    cohort factory: :year_in_review_cohort
    year { cohort.year }
    generated_at { cohort.generated_at }
  end
end
