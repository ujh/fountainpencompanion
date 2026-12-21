require "rails_helper"

describe YearInReview::BuildCohort do
  include YearInReviewHelpers

  let(:cutoff_on) { Date.new(2026, 11, 13) }

  def build_cohort(year: 2026, cutoff_on: self.cutoff_on)
    described_class.new(year:, cutoff_on:).perform
  end

  def fills(user, count, on: Date.new(2026, 6, 1))
    ink = old_ink(user)
    pen = old_pen(user)
    Array.new(count) { fill(user, on:, ink:, pen:) }
  end

  it "stores the cohort of the year with its cutoff, generation time and eligible members" do
    eligible = Array.new(2) { member }
    eligible.each { |user| add_ink(user) }
    add_ink(member, at: Time.utc(2025, 6, 1))

    cohort = travel_to(Time.utc(2026, 11, 13, 9)) { build_cohort }.reload

    expect(cohort).to have_attributes(
      year: 2026,
      cutoff_on: Date.new(2026, 11, 13),
      generated_at: Time.utc(2026, 11, 13, 9),
      user_count: 2,
      pending_user_ids: match_array(eligible.map(&:id)),
      released_at: nil
    )
  end

  it "cuts off at the generation date in UTC by default, and at the end of the year after it" do
    during =
      travel_to(Time.utc(2026, 11, 13, 23, 30)) do
        Time.use_zone("Pacific/Auckland") { described_class.new(year: 2026).perform }
      end
    expect(during.cutoff_on).to eq(Date.new(2026, 11, 13))

    after = travel_to(Time.utc(2027, 1, 6)) { described_class.new(year: 2026).perform }
    expect(after.reload.cutoff_on).to eq(Date.new(2027, 1, 1))
  end

  it "leaves out activity on and after the cutoff" do
    add_ink(member, at: Time.utc(2026, 11, 13))

    expect(build_cohort.user_count).to eq(0)
  end

  it "records the rules the run used" do
    expect(build_cohort.reload.rules).to include(
      "version" => 1,
      "cutoff_on" => "2026-11-13",
      "thresholds" => {
        "named_item" => 20,
        "breakout_owners" => 25,
        "aggregate" => 10,
        "distribution" => 50
      },
      "ranked_metrics" => %w[fills distinct_inks_filled usage_days],
      "system" => include("review_submissions", "catalogue_edits", "suggester_runs")
    )
  end

  it "stores the community numbers of the run" do
    user = member
    add_ink(user, at: Time.utc(2025, 6, 1))
    add_ink(user)
    window = YearInReview::Window.new(year: 2026, cutoff_on:)
    expected =
      YearInReview::Community.new(
        window:,
        activity: YearInReview::Activity.new(window:).perform
      ).perform

    community = build_cohort.reload.community

    expect(community).to eq(expected.deep_stringify_keys.as_json)
  end

  describe "re-running" do
    it "updates the same row and keeps its release" do
      add_ink(member)
      first = build_cohort
      first.update!(released_at: Time.utc(2027, 1, 7))
      add_ink(member)

      second = travel_to(Time.utc(2027, 1, 8)) { build_cohort(cutoff_on: Date.new(2027, 1, 8)) }

      expect(YearInReviewCohort.count).to eq(1)
      expect(second.reload).to have_attributes(
        id: first.id,
        released_at: Time.utc(2027, 1, 7),
        user_count: 2,
        cutoff_on: Date.new(2027, 1, 1),
        generated_at: Time.utc(2027, 1, 8)
      )
    end

    it "leaves other years alone" do
      other = create(:year_in_review_cohort, year: 2025, user_count: 7)

      build_cohort

      expect(other.reload.user_count).to eq(7)
      expect(YearInReviewCohort.pluck(:year)).to contain_exactly(2025, 2026)
    end
  end

  describe "distributions" do
    before { stub_const("YearInReview::BuildCohort::DISTRIBUTION_MIN_PEOPLE", 2) }

    it "freezes a histogram per ranked metric over the members with at least one" do
      fourteen = member
      admin = member(admin: true)
      nine = member
      fills(admin, 9)
      fills(nine, 9)
      fills(fourteen, 14)
      add_ink(member)
      fills(member(spam: true), 20)
      use(fills(nine, 1).first, on: Date.new(2026, 6, 1))
      use(fills(fourteen, 1).first, on: Date.new(2026, 6, 2))
      use(fills(fourteen, 1).first, on: Date.new(2026, 6, 3))

      distributions = build_cohort.reload.distributions

      expect(distributions).to eq(
        "fills" => {
          "n" => 3,
          "hist" => [[9, 1], [10, 1], [16, 1]]
        },
        "distinct_inks_filled" => {
          "n" => 3,
          "hist" => [[1, 1], [2, 1], [3, 1]]
        },
        "usage_days" => {
          "n" => 2,
          "hist" => [[1, 1], [2, 1]]
        }
      )
    end

    it "counts members who hid their rankings like everyone else" do
      hidden = member
      hidden.update!(preferences: { "year_in_review_rankings" => false })
      fills(hidden, 4)
      fills(member, 2)

      expect(build_cohort.reload.distributions["fills"]).to eq("n" => 2, "hist" => [[2, 1], [4, 1]])
    end

    it "leaves out a metric with too few people for a distribution" do
      fills(member, 3)
      fills(member, 4)
      use(fills(member, 1).first, on: Date.new(2026, 6, 1))

      distributions = build_cohort.reload.distributions

      expect(distributions.keys).to eq(%w[fills distinct_inks_filled])
    end

    it "ranks against the stored histogram" do
      fills(member, 9)
      fills(member, 9)
      fills(member, 14)

      cohort = YearInReviewCohort.find(build_cohort.id)

      expect(cohort.top_share(:fills, 14)).to eq(1.fdiv(3))
      expect(cohort.top_share(:fills, 9)).to eq(1.0)
      expect(cohort.top_share(:fills, 10)).to eq(1.fdiv(3))
    end
  end

  describe "snapshot" do
    it "keeps its stored numbers when the data changes afterwards" do
      stub_const("YearInReview::BuildCohort::DISTRIBUTION_MIN_PEOPLE", 2)
      stub_const(
        "YearInReview::Community::THRESHOLDS",
        { named_item: 2, breakout_owners: 2, aggregate: 2 }
      )
      cluster = create(:macro_cluster, manual_ink_name: "Frozen")
      adders = Array.new(3) { member }
      adders.each do |user|
        ink =
          add_ink(
            user,
            at: Time.utc(2026, 6, 1),
            micro_cluster: create(:micro_cluster, macro_cluster: cluster)
          )
        fill(user, on: Date.new(2026, 6, 1), ink:)
      end
      cohort = build_cohort.reload
      community = cohort.community
      distributions = cohort.distributions
      expect(community["most_added_inks"].first["name"]).to include("Frozen")

      cluster.update!(manual_ink_name: "Renamed")
      CurrentlyInked.where(user: adders.first).delete_all
      fills(member, 5)

      expect(YearInReviewCohort.find(cohort.id)).to have_attributes(community:, distributions:)
    end
  end
end
