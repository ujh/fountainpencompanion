require "rails_helper"

describe YearInReview::Window do
  it "covers the whole year when the cutoff is after the year" do
    window = described_class.new(year: 2026, cutoff_on: Date.new(2027, 1, 6))

    expect(window.year_start).to eq(Date.new(2026, 1, 1))
    expect(window.year_end).to eq(Date.new(2027, 1, 1))
    expect(window.cutoff).to eq(Date.new(2027, 1, 1))
    expect(window.dates).to eq(Date.new(2026, 1, 1)...Date.new(2027, 1, 1))
  end

  it "ends at the cutoff date when it is inside the year" do
    window = described_class.new(year: 2026, cutoff_on: Date.new(2026, 11, 13))

    expect(window.cutoff).to eq(Date.new(2026, 11, 13))
    expect(window.dates).to eq(Date.new(2026, 1, 1)...Date.new(2026, 11, 13))
    expect(window.dates).not_to cover(Date.new(2026, 11, 13))
  end

  it "is empty when the cutoff is before the year" do
    window = described_class.new(year: 2026, cutoff_on: Date.new(2025, 6, 1))

    expect(window.cutoff).to eq(Date.new(2026, 1, 1))
    expect(window.dates.to_a).to be_empty
  end

  it "uses UTC times whatever the current time zone" do
    window = described_class.new(year: 2026, cutoff_on: Date.new(2026, 11, 13))

    Time.use_zone("Pacific/Auckland") do
      expect(window.times).to eq(Time.utc(2026)...Time.utc(2026, 11, 13))
      expect(window.year_end_time).to eq(Time.utc(2027))
      expect(window.times.begin.utc_offset).to eq(0)
    end
  end

  it "builds the window of a cohort from its stored cutoff" do
    cohort = build(:year_in_review_cohort, year: 2025, cutoff_on: Date.new(2025, 12, 20))

    window = described_class.for_cohort(cohort)

    expect(window.year).to eq(2025)
    expect(window.cutoff).to eq(Date.new(2025, 12, 20))
  end
end
