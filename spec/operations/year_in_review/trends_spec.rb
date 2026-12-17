require "rails_helper"

describe YearInReview::Trends do
  include YearInReviewHelpers

  let(:cutoff_on) { Date.new(2026, 11, 13) }

  before do
    stub_const(
      "YearInReview::Community::THRESHOLDS",
      YearInReview::Community::THRESHOLDS.merge(aggregate: 1)
    )
  end

  def trends(year: 2026)
    described_class.new(window: YearInReview::Window.new(year:, cutoff_on:)).perform
  end

  def series(name, year: 2026)
    trends(year:)[:series][name]
  end

  def ink_in(user, year, **attributes)
    add_ink(user, at: Time.utc(year, 1, 1), **attributes)
  end

  def fill_in(user, on:, ink: ink_in(user, on.year))
    fill(user, on:, ink:, pen: add_pen(user, at: Time.utc(on.year, 1, 1)))
  end

  def clustered(cluster = create(:macro_cluster, brand_cluster: create(:brand_cluster)))
    create(:micro_cluster, macro_cluster: cluster)
  end

  def approved_review(year)
    create(:ink_review, approved_at: Time.utc(year, 4, 2))
  end

  def do_everything(user, year)
    ink = ink_in(user, year, micro_cluster: clustered)
    usage = fill_in(user, on: Date.new(year, 3, 1), ink:)
    use(usage, on: Date.new(year, 3, 1))
    use(usage, on: Date.new(year, 3, 2))
    submit_review(user, review: approved_review(year), at: Time.utc(year, 4, 1))
    edit_catalogue(user, at: Time.utc(year, 5, 1))
    ink
  end

  it "counts every series per year from the year's events, with the note on the data" do
    veteran = member
    do_everything(veteran, 2025)
    first_ink = do_everything(veteran, 2026)
    newcomer = member(created_at: Time.utc(2026, 2, 1))
    fill_in(
      newcomer,
      on: Date.new(2026, 6, 1),
      ink: ink_in(newcomer, 2026, micro_cluster: clustered(first_ink.micro_cluster.macro_cluster))
    )

    expect(trends).to eq(
      years: [2025, 2026],
      series: {
        members_active: [1, 2],
        fills: [1, 2],
        members_who_filled: [1, 2],
        usage_records: [2, 2],
        usage_writers: [1, 1],
        brands_filled: [1, 1],
        inks_added: [1, 2],
        pens_added: [1, 2],
        review_submissions: [1, 1],
        approved_reviews: [1, 1],
        catalogue_edits: [1, 1],
        inks_first_on_fpc: [1, 1]
      },
      colour_shares: [{ family: "teal", shares: [1.0, 1.0] }],
      note: "based on data still in FPC"
    )
  end

  it "counts the cohort year up to the cutoff and earlier years in full" do
    early, late = Array.new(2) { member }
    fill_in(early, on: Date.new(2024, 6, 1))
    fill_in(early, on: Date.new(2025, 12, 31))
    fill_in(early, on: Date.new(2026, 1, 5))
    fill_in(late, on: Date.new(2026, 6, 1))
    fill_in(late, on: Date.new(2026, 11, 13))

    expect(trends).to include(years: [2024, 2025, 2026])
    expect(series(:fills)).to eq([1, 1, 2])
    expect(trends(year: 2025)).to include(years: [2024, 2025])
    expect(series(:fills, year: 2025)).to eq([1, 1])
  end

  it "starts in 2017, whatever older dates fills have" do
    old_timer = member(created_at: Time.utc(1969, 1, 1))
    [1970, 2006, 2016, 2017, 2018].each do |year|
      fill(old_timer, on: Date.new(year, 6, 1), ink: old_ink(old_timer), pen: old_pen(old_timer))
    end

    result = trends(year: 2018)

    expect(result[:years]).to eq([2017, 2018])
    expect(result[:series][:fills]).to eq([1, 1])
  end

  it "leaves out the years before the first one with data" do
    fill_in(member, on: Date.new(2023, 6, 1))
    fill_in(member, on: Date.new(2024, 6, 1))

    expect(trends(year: 2024)[:years]).to eq([2023, 2024])
  end

  it "is empty for a year before 2017" do
    expect(trends(year: 2016)).to eq(
      years: [],
      series: {
      },
      colour_shares: [],
      note: "based on data still in FPC"
    )
  end

  it "counts each year only the members who had signed up by its end" do
    veteran = member
    fill_in(veteran, on: Date.new(2023, 5, 1))
    fill_in(veteran, on: Date.new(2024, 5, 1))
    newcomer = member(created_at: Time.utc(2024, 3, 1))
    ink = add_ink(newcomer, at: Time.utc(2024, 3, 2))
    pen = add_pen(newcomer, at: Time.utc(2024, 3, 2))
    fill(newcomer, on: Date.new(2023, 6, 1), ink:, pen:)
    fill(newcomer, on: Date.new(2024, 4, 1), ink:, pen:)

    expect(trends(year: 2024)[:series]).to include(
      members_active: [1, 2],
      fills: [1, 2],
      members_who_filled: [1, 2]
    )
  end

  it "leaves out the system's review submissions in every year" do
    admin = member(admin: true)
    person = member
    submit_review(admin, review: approved_review(2023), at: Time.utc(2023, 3, 1))
    submit_review(person, review: approved_review(2023), at: Time.utc(2023, 3, 1))
    submit_review(
      person,
      review: approved_review(2023),
      at: Time.utc(2023, 3, 2),
      extra_data: {
        "explanation" => "Found by the review finder"
      }
    )
    submit_review(person, review: approved_review(2024), at: Time.utc(2024, 3, 1))
    submit_review(admin, review: approved_review(2026), at: Time.utc(2026, 3, 1))

    expect(trends[:series]).to include(
      members_active: [1, 1, nil, 1],
      review_submissions: [1, 1, nil, 1],
      approved_reviews: [1, 1, nil, 1]
    )
  end

  it "leaves out catalogue edits without a member" do
    editor = member
    edit_catalogue(editor, at: Time.utc(2025, 5, 1))
    edit_catalogue(editor, at: Time.utc(2026, 5, 1))
    edit_catalogue(nil, at: Time.utc(2026, 5, 2))

    expect(series(:catalogue_edits)).to eq([1, 1])
  end

  it "counts the distinct brands of public inks in micro clusters that are not ignored" do
    filler = member
    brand = create(:brand_cluster)
    fill_in(filler, on: Date.new(2025, 6, 1), ink: ink_in(filler, 2025, micro_cluster: clustered))
    2.times do
      ink =
        ink_in(filler, 2026, micro_cluster: clustered(create(:macro_cluster, brand_cluster: brand)))
      fill_in(filler, on: Date.new(2026, 6, 1), ink:)
    end
    fill_in(
      filler,
      on: Date.new(2026, 6, 1),
      ink: ink_in(filler, 2026, micro_cluster: clustered, private: true)
    )
    ignored = clustered.tap { |micro_cluster| micro_cluster.update!(ignored: true) }
    fill_in(filler, on: Date.new(2026, 6, 1), ink: ink_in(filler, 2026, micro_cluster: ignored))

    expect(series(:brands_filled)).to eq([1, 1])
  end

  it "counts the inks first added to FPC, private ones included" do
    first, second = Array.new(2) { member }
    cluster = create(:macro_cluster)
    ink_in(first, 2025, micro_cluster: clustered(cluster))
    ink_in(second, 2026, micro_cluster: clustered(cluster))
    ink_in(second, 2026, micro_cluster: clustered, private: true)

    expect(series(:inks_first_on_fpc)).to eq([1, 1])
  end

  describe "privacy thresholds" do
    before do
      stub_const(
        "YearInReview::Community::THRESHOLDS",
        YearInReview::Community::THRESHOLDS.merge(aggregate: 2)
      )
    end

    it "leaves out a year's value with fewer members behind it than the aggregate threshold" do
      [2024, 2025].each { |year| Array.new(2) { fill_in(member, on: Date.new(year, 6, 1)) } }
      fill_in(member, on: Date.new(2026, 6, 1))
      ink_in(member, 2026)

      expect(trends[:series]).to include(
        members_active: [2, 2, 2],
        fills: [2, 2, nil],
        members_who_filled: [2, 2, nil]
      )
    end

    it "leaves out a year's colour share with fewer members behind it than the threshold" do
      colours = %w[#1b75d9 #9a1c76]
      [2024, 2025].each do |year|
        2.times do
          user = member
          colours.each do |color|
            ink = ink_in(user, year, color:, micro_cluster: clustered)
            fill_in(user, on: Date.new(year, 6, 1), ink:)
          end
        end
      end
      loner = member
      purple_ink = ink_in(loner, 2026, color: colours.last, micro_cluster: clustered)
      2.times { |day| fill_in(loner, on: Date.new(2026, 6, day + 1), ink: purple_ink) }

      result = trends

      expect(result[:colour_shares]).to eq(
        [{ family: "blue", shares: [0.5, 0.5, nil] }, { family: "purple", shares: [0.5, 0.5, nil] }]
      )
      expect(result).not_to have_key(:rising_colour)
    end
  end

  describe "degenerate series" do
    it "drops a series without values or with a value in a single year" do
      user = member
      ink_in(user, 2025)
      fill_in(user, on: Date.new(2026, 6, 1))

      expect(trends[:series]).to eq(members_active: [1, 1], inks_added: [1, 1])
    end
  end

  describe "colours" do
    def fill_colour(user, on:, color:, micro_cluster: clustered, **attributes)
      fill_in(user, on:, ink: ink_in(user, on.year, color:, micro_cluster:, **attributes))
    end

    it "shares each year's public fills out by colour family and finds the rising colour" do
      user = member
      blue = "#1b75d9"
      purple = "#9a1c76"
      fill_colour(user, on: Date.new(2025, 6, 1), color: blue)
      fill_colour(user, on: Date.new(2025, 6, 1), color: purple)
      fill_colour(user, on: Date.new(2026, 6, 1), color: blue)
      3.times { fill_colour(user, on: Date.new(2026, 6, 1), color: purple) }
      [2025, 2026].each do |year|
        fill_colour(user, on: Date.new(year, 6, 1), color: "#d91b1b", private: true)
      end

      result = trends

      expect(result[:colour_shares]).to eq(
        [{ family: "purple", shares: [0.5, 0.75] }, { family: "blue", shares: [0.5, 0.25] }]
      )
      expect(result[:rising_colour]).to eq(
        family: "purple",
        share: 0.75,
        previous_share: 0.5,
        change: 0.25
      )
    end

    it "leaves out fills of inks outside a micro cluster that is not ignored" do
      user = member
      ignored = clustered.tap { |micro_cluster| micro_cluster.update!(ignored: true) }
      [2025, 2026].each do |year|
        fill_colour(user, on: Date.new(year, 6, 1), color: "#1b75d9")
        fill_colour(user, on: Date.new(year, 6, 1), color: "#9a1c76", micro_cluster: nil)
        fill_colour(user, on: Date.new(year, 6, 1), color: "#d91b1b", micro_cluster: ignored)
      end

      expect(trends[:colour_shares]).to eq([{ family: "blue", shares: [1.0, 1.0] }])
    end

    it "has no rising colour when no family's share grew" do
      user = member
      fill_colour(user, on: Date.new(2025, 6, 1), color: "#1b75d9")
      fill_colour(user, on: Date.new(2026, 6, 1), color: "#1b75d9")

      expect(trends).not_to have_key(:rising_colour)
    end
  end

  it "agrees with the community numbers in the cohort year" do
    admin = member(admin: true)
    people = Array.new(3) { member }
    people.each { |user| do_everything(user, 2025) }
    people.each { |user| do_everything(user, 2026) }
    do_everything(admin, 2026)
    submit_review(
      admin,
      review: approved_review(2026),
      at: Time.utc(2026, 3, 1),
      extra_data: {
        "explanation" => nil
      }
    )
    edit_catalogue(nil, at: Time.utc(2026, 5, 2))
    fill_in(member(spam: true), on: Date.new(2026, 6, 1))
    ink_in(people.first, 2026, micro_cluster: clustered, private: true)
    window = YearInReview::Window.new(year: 2026, cutoff_on:)
    activity = YearInReview::Activity.new(window:).perform
    community = YearInReview::Community.new(window:, activity:).perform
    numbers = community[:numbers]
    built = community[:built_by_the_community]

    cohort_year = trends[:series].transform_values(&:last)

    expect(cohort_year).to eq(
      members_active: community[:hero][:active_members],
      fills: numbers[:fills][:count],
      members_who_filled: numbers[:fills][:members],
      usage_records: numbers[:usage_records][:count],
      usage_writers: numbers[:usage_records][:members],
      brands_filled: community[:brands][:long_tail][:brands_filled],
      inks_added: numbers[:inks_added][:count],
      pens_added: numbers[:pens_added][:count],
      review_submissions: built[:review_submissions][:count],
      approved_reviews: built[:approved_reviews][:count],
      catalogue_edits: built[:catalogue_edits]["all"]["versions"],
      inks_first_on_fpc: built[:first_on_fpc][:count]
    )
  end
end
