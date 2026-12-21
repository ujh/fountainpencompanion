require "rails_helper"

describe Admins::YearInReviewsController do
  include YearInReviewRecapData
  include YearInReviewHelpers

  let(:admin) { create(:user, :admin) }
  let(:cohort) do
    create(
      :year_in_review_cohort,
      year: 2026,
      cutoff_on: Date.new(2027),
      generated_at: Time.utc(2027, 1, 5, 10),
      user_count: 7,
      community: {
      },
      distributions: {
      }
    )
  end

  def document
    Nokogiri.HTML(response.body)
  end

  describe "#index" do
    it "requires an admin" do
      sign_in(create(:user))

      get "/admins/year_in_reviews"

      expect(response).to redirect_to(new_user_session_path)
    end

    it "requires a signed in user" do
      get "/admins/year_in_reviews"

      expect(response).to redirect_to(new_user_session_path)
    end

    it "lists each cohort with its state and recaps per profile" do
      released = create(:year_in_review_cohort, :released, year: 2025, user_count: 2)
      create(:year_in_review, cohort: released, profile: "P2")
      create(:year_in_review, cohort: released, profile: "welcome")
      2.times { create(:year_in_review, cohort:, profile: "P1") }
      sign_in(admin)

      get "/admins/year_in_reviews"

      expect(response).to be_successful
      years = document.css("section[data-year]").map { |section| section["data-year"] }
      expect(years).to eq(%w[2026 2025])
      rows =
        document
          .css("section[data-year='2026'] table")
          .first
          .css("tr")
          .to_h { |row| [row.at_css("th").text, row.at_css("td").text] }
      expect(rows).to include(
        "Cutoff" => "2027-01-01",
        "Released" => "no",
        "Eligible members" => "7",
        "Recaps" => "2"
      )
      profiles =
        document
          .css("section[data-year='2025'] tbody")
          .last
          .css("tr")
          .map { |row| row.css("td").first(2).map(&:text) }
      expect(profiles).to eq([%w[P2 1], %w[welcome 1]])
      released_row =
        document
          .css("section[data-year='2025'] tr")
          .find { |row| row.at_css("th")&.text == "Released" }
      expect(released_row.at_css("td").text).not_to eq("no")
    end

    it "shows when each cohort was generated and released and how many members are pending" do
      cohort.update!(pending_user_ids: Array.new(1203) { |index| index + 1 })
      create(
        :year_in_review_cohort,
        year: 2025,
        generated_at: Time.utc(2026, 1, 2, 5),
        released_at: Time.utc(2026, 1, 3, 5, 15),
        pending_user_ids: []
      )
      sign_in(admin)

      get "/admins/year_in_reviews"

      state =
        %w[2026 2025].to_h do |year|
          rows = document.css("section[data-year='#{year}'] table").first.css("tr")
          [year, rows.to_h { |row| [row.at_css("th").text, row.at_css("td").text] }]
        end
      expect(state["2026"]).to include(
        "Generated" => "05 Jan 10:00",
        "Released" => "no",
        "Pending members" => "1,203"
      )
      expect(state["2025"]).to include(
        "Generated" => "02 Jan 05:00",
        "Released" => "03 Jan 05:15",
        "Pending members" => "0"
      )
    end

    it "says that the rollout generates the first year" do
      sign_in(admin)

      get "/admins/year_in_reviews"

      expect(document.at_css("p.text-muted").text).to eq(
        "No year has been generated yet. YearInReviewRollout generates the previous year from January 2."
      )
    end

    it "links up to three sample members per profile by id only" do
      recaps = Array.new(4) { create(:year_in_review, cohort:, profile: "P3") }
      recaps.each { |recap| recap.user.update!(name: "Named #{recap.user_id}") }
      sign_in(admin)

      get "/admins/year_in_reviews"

      links = document.css("section[data-year='2026'] td a").map { |link| link["href"] }
      expect(links).to eq(
        recaps
          .map(&:user_id)
          .sort
          .first(3)
          .map { |id| admins_year_in_review_user_path(year: 2026, user_id: id) }
      )
      recaps.each do |recap|
        expect(response.body).not_to include(recap.user.email, "Named #{recap.user_id}")
      end
    end

    it "shows the stored community image and the published blog post" do
      blog_post =
        create(:blog_post, title: "FPC 2026 in ink", published_at: Time.utc(2027, 1, 6, 5, 15))
      cohort.update!(
        released_at: Time.utc(2027, 1, 6, 5),
        community_image_url: "https://fpc.nyc3.cdn.digitaloceanspaces.com/c.png",
        blog_post:
      )
      sign_in(admin)

      get "/admins/year_in_reviews"

      announcement = document.at_css("[data-announcement='2026']")
      expect(announcement.at_css("img")["src"]).to eq(
        "https://fpc.nyc3.cdn.digitaloceanspaces.com/c.png"
      )
      expect(announcement.at_css("a[href='#{blog_path(blog_post)}']").text).to eq("FPC 2026 in ink")
      expect(announcement.text.squish).to include("(published 06 Jan 05:15)")
    end

    it "previews the community card and links an unpublished blog post before the rollout stored them" do
      cohort
      draft = create(:blog_post, title: "Draft")
      create(:year_in_review_cohort, year: 2025, blog_post: draft)
      sign_in(admin)

      get "/admins/year_in_reviews"

      announcement = document.at_css("[data-announcement='2026']")
      preview = announcement.at_css("img[data-preview='community']")
      svg = Base64.decode64(preview["src"].delete_prefix("data:image/svg+xml;base64,"))
      expect(Nokogiri.XML(svg, &:strict).root.name).to eq("svg")
      expect(svg).to include("FPC 2026 in ink")
      expect(announcement.text.squish).to include(
        "No community image stored yet; it is stored when the blog post is made.",
        "No blog post yet: the rollout publishes it after the release."
      )
      draft_link =
        document.at_css("[data-announcement='2025'] a[href='#{edit_admins_blog_post_path(draft)}']")
      expect(draft_link.text).to eq("Draft")
      expect(document.at_css("[data-announcement='2025']").text.squish).to include(
        "(not published yet)"
      )
    end

    it "links the page from the admin navigation" do
      sign_in(admin)

      get "/admins/dashboard"

      expect(document.css("#header a").map { |link| link["href"] }).to include(
        admins_year_in_reviews_path
      )
    end
  end

  describe "#show" do
    before { cohort }

    let(:previewed) do
      member.tap do |user|
        ink = old_ink(user, brand_name: "Preview", ink_name: "Ink", color: "#336699")
        3.times { |day| fill(user, ink:, on: Date.new(2026, 3, day + 1)) }
      end
    end

    it "requires an admin" do
      sign_in(create(:user))

      get "/admins/year_in_reviews/2026/users/#{previewed.id}"

      expect(response).to redirect_to(new_user_session_path)
    end

    it "renders the stored recap with the application layout and the card partials" do
      create(:year_in_review, user: previewed, cohort:, profile: "P1", data: recap_data(year: 2026))
      sign_in(admin)

      get "/admins/year_in_reviews/2026/users/#{previewed.id}"

      expect(response).to be_successful
      expect(response.body).to include("fpc-footer")
      expect(document.at_css(".fpc-yir-preview").text.squish).to include(
        "Admin preview of user #{previewed.id}'s 2026 recap.",
        "Stored recap, profile P1"
      )
      expect(document.at_css(".fpc-yir__intro").text.squish).to start_with(
        "It counts everything from 1 January 2026"
      )
      expect(response.body).not_to include("Only you can see this page")
      YearInReviewsHelper::YEAR_IN_REVIEW_CARD_PARTIALS.each_key do |type|
        expect(document.css("[data-card='#{type}']")).to be_present, "#{type} is missing"
      end
    end

    it "shows the member's landscape and story share images with their current choices" do
      recap =
        create(
          :year_in_review,
          user: previewed,
          cohort:,
          profile: "P1",
          data: recap_data(year: 2026)
        )
      recap.update!(share_options: { "name" => true, "pen" => false })
      sign_in(admin)

      get "/admins/year_in_reviews/2026/users/#{previewed.id}"

      section = document.at_css("[data-section='share_images']")
      expect(section.text.squish).to include("(name shown, pen hidden)")
      expect(section.css("img[data-share='image']").map { _1["data-size"] }).to eq(
        %w[landscape story]
      )
      expect(section.css("img").map { _1["src"] }).to all(start_with("data:image/svg+xml;base64,"))
    end

    it "hides the rankings of a member who turned them off, as the member sees the page" do
      previewed.update!(preferences: { "year_in_review_rankings" => false })
      create(:year_in_review, user: previewed, cohort:, profile: "P1", data: recap_data(year: 2026))
      sign_in(admin)

      get "/admins/year_in_reviews/2026/users/#{previewed.id}"

      expect(document.css("[data-card='ranking']")).to be_empty
      expect(document.at_css("[data-section='rankings-hidden']")).to be_present
    end

    it "builds a recap on the fly for a member without one and does not save it" do
      sign_in(admin)

      expect { get "/admins/year_in_reviews/2026/users/#{previewed.id}" }.not_to change(
        YearInReview,
        :count
      )

      expect(response).to be_successful
      expect(document.at_css(".fpc-yir-preview").text.squish).to include(
        "Not stored: built just now and not saved, profile P2."
      )
      expect(document.at_css("[data-card='fills']").text).to include("3")
      expect(response.body).to include("Preview Ink")
    end

    it "says so when the member is not eligible or had no activity in the year" do
      quiet = member
      sign_in(admin)

      get "/admins/year_in_reviews/2026/users/#{quiet.id}"

      expect(response).to be_successful
      expect(document.at_css(".fpc-yir-preview").text.squish).to include(
        "They are not eligible or had no activity in the year, so they get no recap."
      )
      expect(response.body).not_to include("data-card")
    end

    it "returns not found for a year without a cohort or an unknown user" do
      sign_in(admin)

      get "/admins/year_in_reviews/2024/users/#{previewed.id}"
      expect(response).to have_http_status(:not_found)

      sign_in(admin)
      get "/admins/year_in_reviews/2026/users/0"
      expect(response).to have_http_status(:not_found)
    end
  end
end
