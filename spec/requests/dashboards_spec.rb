require "rails_helper"

describe "Dashboard" do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }

  def banner
    Nokogiri.HTML(response.body).at_css("[data-banner='year-in-review']")
  end

  def recap(year:, released: true, member: user)
    cohort =
      create(:year_in_review_cohort, year:, released_at: (Time.utc(year + 1, 1, 6) if released))
    create(:year_in_review, user: member, cohort:)
  end

  before { sign_in(user) }

  it "links a member to their recap of a released year and the community page" do
    recap(year: 2026)

    travel_to(Time.utc(2027, 1, 10)) { get "/dashboard" }

    expect(response).to be_successful
    expect(banner.text.squish).to eq(
      "Your 2026 in ink is ready: see your Year in Review, or look at the community's 2026."
    )
    expect(banner.css("a").map { |link| link["href"] }).to eq(
      %w[/year_in_review/2026 /year_in_review/2026/community]
    )
  end

  it "shows the banner until the end of February" do
    recap(year: 2026)

    travel_to(Time.utc(2027, 2, 28, 12)) { get "/dashboard" }

    expect(banner).to be_present
  end

  it "hides the banner from March 1 of the following year" do
    recap(year: 2026)

    travel_to(Time.utc(2027, 3, 1, 12)) { get "/dashboard" }

    expect(banner).to be_nil
  end

  it "ends the banner on March 1 in the member's time zone" do
    user.update!(time_zone: "Pacific/Auckland")
    recap(year: 2026)

    travel_to(Time.utc(2027, 2, 28, 12)) { get "/dashboard" }

    expect(banner).to be_nil
  end

  it "keeps the banner until March 1 in the member's time zone" do
    user.update!(time_zone: "Pacific/Honolulu")
    recap(year: 2026)

    travel_to(Time.utc(2027, 3, 1, 6)) { get "/dashboard" }

    expect(banner).to be_present
  end

  it "hides the banner for a year that is not released, also from admins" do
    user.update!(admin: true)
    recap(year: 2026, released: false)

    travel_to(Time.utc(2027, 1, 10)) { get "/dashboard" }

    expect(banner).to be_nil
  end

  it "hides the banner from members without a recap of the year" do
    recap(year: 2026, member: create(:user))

    travel_to(Time.utc(2027, 1, 10)) { get "/dashboard" }

    expect(banner).to be_nil
  end

  it "looks the banner up with one query" do
    recap(year: 2026)
    recap(year: 2025)

    queries = []
    callback = lambda { |*, payload| queries << payload[:sql] unless payload[:name] == "SCHEMA" }
    travel_to(Time.utc(2027, 1, 10)) do
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get "/dashboard" }
    end

    expect(queries.grep(/year_in_review/).size).to eq(1)
    expect(banner.css("a").first["href"]).to eq("/year_in_review/2026")
  end
end
