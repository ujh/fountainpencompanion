require "rails_helper"
require "active_record/testing/query_assertions"

describe "Year in Review community page" do
  include RSpec::Rails::MinitestAssertionAdapter
  include ActiveRecord::Assertions::QueryAssertions
  include YearInReviewCommunityData

  let(:community) { community_data }
  let(:cohort) { create(:year_in_review_cohort, :released, year: 2025, community:) }

  def document
    Nokogiri.HTML(response.body)
  end

  def text_of(node)
    node.xpath(".//text()").map(&:text).join(" ").squish.gsub(%r{ (?=[,.;:)])}, "").gsub("( ", "(")
  end

  def page_text
    text_of(document.at_css("#content"))
  end

  def section(name)
    document.at_css("[data-section='#{name}']")
  end

  def section_text(name)
    text_of(section(name))
  end

  def sections
    document.css("[data-section]").map { |node| node["data-section"] }
  end

  def meta(property)
    document.at_css("meta[property='#{property}'], meta[name='#{property}']")&.[]("content")
  end

  describe "release gate" do
    let(:cohort) { create(:year_in_review_cohort, year: 2025, community:) }

    it "hides an unreleased year from logged out visitors" do
      cohort

      get "/year_in_review/2025/community"

      expect(response).to have_http_status(:not_found)
    end

    it "hides an unreleased year from members" do
      cohort
      sign_in(create(:user))

      get "/year_in_review/2025/community"

      expect(response).to have_http_status(:not_found)
    end

    it "shows an unreleased year to admins with a notice" do
      cohort
      sign_in(create(:user, :admin))

      get "/year_in_review/2025/community"

      expect(response).to be_successful
      expect(page_text).to include("Not released yet: only admins can see the 2025 Year in Review.")
      expect(section("hero")).to be_present
    end

    it "shows a released year to logged out visitors, without the notice" do
      cohort.update!(released_at: Time.current)

      get "/year_in_review/2025/community"

      expect(response).to be_successful
      expect(page_text).not_to include("Not released yet")
      expect(section("hero")).to be_present
      expect(document.at_css("a[href='#{new_user_registration_path}']")).to be_present
    end

    it "offers logged out visitors to log in and see their own recap" do
      cohort.update!(released_at: Time.current)

      get "/year_in_review/2025/community"

      expect(text_of(document.at_css(".fpc-yir__intro"))).to end_with(
        "Log in to see your own 2025, or sign up to get your own Year in Review next time."
      )
      expect(document.css(".fpc-yir__intro a").map { |link| [link.text, link["href"]] }).to eq(
        [["Log in", new_user_session_path], ["sign up", new_user_registration_path]]
      )
    end

    it "brings a member who logs in from the page to their own recap" do
      cohort.update!(released_at: Time.current)
      member = create(:user, password: "a-long-password")

      get "/year_in_review/2025/community"
      post "/users/sign_in", params: { user: { email: member.email, password: "a-long-password" } }

      expect(response).to redirect_to("/year_in_review/2025")
    end

    it "keeps the dashboard as the place a member lands after logging in elsewhere" do
      cohort.update!(released_at: Time.current)
      member = create(:user, password: "a-long-password")
      sign_in(member)

      get "/year_in_review/2025/community"
      sign_out(member)
      post "/users/sign_in", params: { user: { email: member.email, password: "a-long-password" } }

      expect(response).not_to redirect_to("/year_in_review/2025")
    end

    it "shows a released year to members, with a link to their own recap" do
      cohort.update!(released_at: Time.current)
      sign_in(create(:user))

      get "/year_in_review/2025/community"

      expect(response).to be_successful
      expect(document.at_css("#content a[href='/year_in_review/2025']").text).to eq(
        "See your own 2025"
      )
    end

    it "returns not found for a year without a cohort" do
      cohort
      sign_in(create(:user, :admin))

      get "/year_in_review/2024/community"

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "sections" do
    it "renders every section in order from the stored community" do
      cohort

      get "/year_in_review/2025/community"

      expect(sections).to eq(
        %w[
          hero
          numbers
          top_inks
          most_added_inks
          rising_inks
          breakout_inks
          colours
          brands
          pens
          rhythm
          built_by_the_community
          trends
        ]
      )
      expect(section_text("hero")).to eq(
        "2,712 members busy with ink 43,908 fills 5,416 different inks filled"
      )
      expect(section_text("numbers")).to include(
        "43,908 fills logged by 1,409 members",
        "142,366 usage records from 574 members who track writing days",
        "120,147 inks added by 2,234 members",
        "31,869 pens added by 1,934 members",
        "4,473 samples finished by 522 members",
        "3,668 pens moved on by 619 members",
        "1,568 new members"
      )
      expect(section_text("numbers")).not_to include("1,568 new members by")
      expect(section_text("top_inks")).to include(
        "Grape Ink Filled by 189 members (276 fills): no ink was filled by more members.",
        "The rest of the top 3 Sky Ink 184 members Copper Ink 170 members"
      )
      expect(section("top_inks").at_css("ol")["start"]).to eq("2")
      expect(section_text("most_added_inks")).to include(
        "Grape Ink 345 members Iced Coffee Ink 204 members",
        "By members who added them to their collection in 2025."
      )
      expect(section_text("rising_inks")).to include(
        "Already on FPC before 2025, and added by many more members than in 2024.",
        "Grape Ink 101 → 189 members Teal Ink 14 → 67 members",
        "Members who added them to their collection in 2024 and in 2025."
      )
      expect(section_text("breakout_inks")).to include(
        "Iced Coffee Ink In 204 collections. First added in April 2025.",
        "Advent Line 2025 25 inks, in about 83 collections each. First added in September 2025."
      )
      expect(section_text("colours")).to include(
        "Mostly blue: 25.6% of fills.",
        "Blue 25.6% Purple 11.8% Yellow 1.2%",
        "The 2 inks filled by the most members, in order."
      )
      expect(section_text("brands")).to include(
        "Big Brand 19.7% of fills",
        "42.1% of fills",
        "294 brands filled in all."
      )
      expect(section_text("pens")).to include(
        "Demo Pen 418 members",
        "By members who filled them, among pens matched to a model (49.4% of fills)."
      )
      expect(section_text("rhythm")).to include(
        "Most pens were filled on a Sunday.",
        "Most writing days were logged on a Monday.",
        "5.8% of fills on the 1st of a month"
      )
      expect(section_text("built_by_the_community")).to include(
        "181 members made FPC better",
        "2,142 review submissions from 55 members",
        "2,008 reviews added to ink pages, submitted by 47 members",
        "452 inks got their very first review",
        "2,486 inks were added to FPC for the first time, by 510 members",
        "312 loves for helpful reviews, from 41 members",
        "27 problems reported by 12 members",
        "822 ink and brand pages improved by 151 members",
        "704 inks got their first description",
        "64 ink names fixed"
      )
    end

    it "shows the swatches of the inks and colour families" do
      cohort

      get "/year_in_review/2025/community"

      expect(section("top_inks").css(".fpc-yir-swatch").map { |swatch| swatch["style"] }).to eq(
        ["background-color: #9a1c76", "background-color: #1b75d9", "background-color: #9d491e"]
      )
      expect(
        section("breakout_inks").css(".fpc-yir-strip__swatch").map { |swatch| swatch["style"] }
      ).to eq(%w[#957e73 #186a83 #4f2799 #564030].map { |hex| "background-color: #{hex}" })
      swatches = document.css("[data-card='colour_swatches'] .fpc-yir-strip__swatch")
      expect(swatches.map { |swatch| [swatch["title"], swatch["style"]] }).to eq(
        [["Grape Ink", "background-color: #9a1c76"], ["Sky Ink", "background-color: #1b75d9"]]
      )
      expect(
        document.css("[data-card='colour_families'] .fpc-yir-bars__bar").map { |bar| bar["style"] }
      ).to eq(
        [
          "width: 100%; background-color: #1f5fbf",
          "width: 46%; background-color: #7d3c98",
          "width: 5%; background-color: #f1c40f"
        ]
      )
    end

    it "leaves out the sections that are not stored, without zeros" do
      community =
        community_data.slice("hero", "top_inks").merge(
          "hero" => {
            "active_members" => 40
          },
          "numbers" => {
          },
          "trends" => {
          }
        )
      create(:year_in_review_cohort, :released, year: 2025, community:)

      get "/year_in_review/2025/community"

      expect(response).to be_successful
      expect(sections).to eq(%w[hero top_inks])
      expect(section_text("hero")).to eq("40 members busy with ink")
      expect(page_text).not_to match(/\b0\b/)
      expect(page_text).not_to include("Over the years", "Built by the community", "Rhythm")
    end

    it "renders an empty community with the intro only" do
      create(:year_in_review_cohort, :released, year: 2025, community: {})

      get "/year_in_review/2025/community"

      expect(response).to be_successful
      expect(sections).to be_empty
      expect(text_of(document.at_css(".fpc-yir__intro"))).to eq(
        "The year of the whole community on Fountain Pen Companion, from 1 January 2025 up to the " \
          "end of 2025. Counts only: no member is named here. Log in to see your own 2025, or sign " \
          "up to get your own Year in Review next time."
      )
    end

    it "leaves out the parts of a section that are not stored" do
      community["top_inks"] = community["top_inks"].first(1)
      community["pens"].delete("model_coverage")
      community["rhythm"] = { "first_of_month" => community["rhythm"]["first_of_month"] }
      community["built_by_the_community"] = {
        "catalogue_edits" => {
          "name_fixes" => {
            "items" => 64,
            "editors" => 12
          }
        }
      }
      cohort

      get "/year_in_review/2025/community"

      expect(document.css("[data-card='top_inks']")).to be_empty
      expect(section_text("top_inks")).to eq(
        "Most filled Grape Ink Filled by 189 members (276 fills): no ink was filled by more members."
      )
      expect(section_text("pens")).to include(
        "By members who filled them, among pens matched to a model."
      )
      expect(document.css("[data-card^='rhythm_']")).to be_empty
      expect(section_text("built_by_the_community")).to include("64 ink names fixed")
      expect(document.css("[data-card='contributions']")).to be_empty
    end

    it "escapes the names it shows" do
      community["top_inks"].first["name"] = "<script>alert(1)</script> & Ink"
      community["brands"]["top"].first["name"] = "<b>Brand</b>"
      cohort

      get "/year_in_review/2025/community"

      expect(response.body).not_to include("<script>alert(1)</script>", "<b>Brand</b>")
      expect(response.body).to include("&lt;script&gt;alert(1)&lt;/script&gt; &amp; Ink")
    end

    it "drops swatches whose colour is not a hex colour" do
      community["colours"]["swatches"] = [
        { "name" => "Bad", "hex" => "red; background-image: url(https://example.com/x)" },
        { "name" => "Good", "hex" => "#abcdef" }
      ]
      cohort

      get "/year_in_review/2025/community"

      expect(response.body).not_to include("example.com/x")
      expect(
        document
          .css("[data-card='colour_swatches'] .fpc-yir-strip__swatch")
          .map { |swatch| swatch["title"] }
      ).to eq(["Good"])
    end

    it "names no member" do
      member = create(:user, name: "Visible Contributor")
      create(:year_in_review, user: member, cohort:)

      get "/year_in_review/2025/community"

      expect(response.body).not_to include("Visible Contributor")
      expect(document.css("a").map { |link| link["href"] }.grep(%r{\A/users/\d})).to be_empty
    end
  end

  describe "trends" do
    it "shows every trend with gaps for years without a value" do
      cohort

      get "/year_in_review/2025/community"

      trends = document.css("[data-trend]").map { |trend| trend["data-trend"] }
      expect(trends).to eq(%w[rising_colour fills catalogue_edits inks_first_on_fpc colour_shares])
      edits = document.at_css("[data-trend='catalogue_edits']")
      years = edits.css(".fpc-yir-trend__year")
      expect(years.map { |year| year["data-year"] }).to eq(%w[2021 2022 2023 2024 2025])
      expect(years.map { |year| year.at_css(".fpc-yir-trend__gap").present? }).to eq(
        [true, true, false, false, false]
      )
      expect(edits.css(".fpc-yir-trend__bar").map { |bar| bar["style"] }).to eq(
        ["height: 67%;", "height: 100%;", "height: 69%;"]
      )
      expect(edits.at_css("[role='img']")["aria-label"]).to eq(
        "Ink and brand page edits: 2021: no data, 2022: no data, 2023: 910, 2024: 1,355, 2025: 934"
      )
      brown = document.at_css("[data-trend='colour_shares'] [data-family='brown']")
      expect(brown.css(".fpc-yir-trend__gap").size).to eq(1)
      expect(brown.at_css("[role='img']")["aria-label"]).to eq(
        "brown: 2021: no data, 2022: 7.8%, 2023: 8.7%, 2024: 9.5%, 2025: 10.3%"
      )
    end

    it "labels every trend as based on the data still in FPC, with the caveats" do
      cohort

      get "/year_in_review/2025/community"

      trends = document.css(".fpc-yir-trend")
      expect(trends.size).to eq(4)
      trends.each { |trend| expect(text_of(trend)).to include("Based on data still in FPC.") }
      expect(text_of(document.at_css("[data-trend='catalogue_edits']"))).to include(
        "Edits are only recorded since mid-2023, so 2023 is partial."
      )
      expect(text_of(document.at_css("[data-trend='inks_first_on_fpc']"))).to include(
        "In FPC's first years the catalogue was nearly empty",
        "those years are inflated"
      )
      expect(text_of(document.at_css("[data-trend='rising_colour']"))).to eq(
        "Rising colour: brown, 10.3% of fills in 2025, up from 9.5% in 2024."
      )
      expect(section_text("trends")).to include("Every year since 2021, based on data still in FPC")
    end

    it "orders the colour families as stored" do
      community["trends"]["colour_shares"].reverse!
      cohort

      get "/year_in_review/2025/community"

      families = document.css("[data-trend='colour_shares'] [data-family]")
      expect(families.map { |family| family["data-family"] }).to eq(%w[brown blue])
    end

    it "shows no rising colour when none is stored and skips unknown series" do
      community["trends"].delete("rising_colour")
      community["trends"]["series"]["retired_series"] = [1, 2, 3, 4, 5]
      cohort

      get "/year_in_review/2025/community"

      expect(document.at_css("[data-trend='rising_colour']")).to be_nil
      expect(document.at_css("[data-trend='retired_series']")).to be_nil
      expect(section("trends")).to be_present
    end
  end

  describe "links" do
    it "links only the inks, brands and pens that still exist, with one query" do
      ink = create(:macro_cluster)
      brand = create(:brand_cluster)
      pen = create(:pens_model)
      missing = [ink.id, brand.id, pen.id].max + 1_000
      community.replace(
        community_data(
          ink_ids: [ink.id, missing, missing + 1],
          brand_id: missing + 2,
          pen_id: pen.id
        )
      )
      community["brands"]["top"] << {
        "name" => "Kept Brand",
        "brand_cluster_id" => brand.id,
        "share" => 0.1
      }
      cohort
      get "/year_in_review/2025/community"

      assert_queries_count(2) do
        assert_queries_match(/macro_clusters|brand_clusters|pens_models/, count: 1) do
          get "/year_in_review/2025/community"
        end
      end

      links = document.css("[data-section] a").map { |link| [link.text, link["href"]] }
      expect(links).to contain_exactly(
        ["Grape Ink", ink_path(ink.id)],
        ["Grape Ink", ink_path(ink.id)],
        ["Grape Ink", ink_path(ink.id)],
        ["", ink_path(ink.id)],
        ["Kept Brand", brand_path(brand.id)],
        ["Demo Pen", pen_model_path(pen.id)],
        ["browse the inks", brands_path]
      )
      expect(section_text("top_inks")).to include("Sky Ink", "Copper Ink")
      expect(section_text("brands")).to include("Big Brand")
    end
  end

  describe "community card" do
    def svg
      Nokogiri.XML(response.body, &:strict)
    end

    it "is an SVG image of the released year for anyone" do
      cohort.update!(released_at: Time.current)

      get "/year_in_review/2025/community.svg"

      expect(response).to be_successful
      expect(response.media_type).to eq("image/svg+xml")
      expect(response.headers["Cache-Control"]).to eq("max-age=300, private")
      expect(%w[width height].map { svg.root[_1] }).to eq(%w[1200 630])
      expect(svg.xpath("//text()").map(&:text).join(" ").squish).to include(
        "FPC 2025 in ink",
        "Most added Grape Ink"
      )
    end

    it "is hidden before the release, except from admins" do
      cohort.update!(released_at: nil)

      get "/year_in_review/2025/community.svg"
      expect(response).to have_http_status(:not_found)

      sign_in(create(:user))
      get "/year_in_review/2025/community.svg"
      expect(response).to have_http_status(:not_found)

      sign_in(create(:user, :admin))
      get "/year_in_review/2025/community.svg"
      expect(response).to be_successful
      expect(response.media_type).to eq("image/svg+xml")
    end

    it "does not become the page a visitor returns to after logging in" do
      cohort.update!(released_at: Time.current)
      member = create(:user, password: "a-long-password")

      get "/year_in_review/2025/community.svg"
      post "/users/sign_in", params: { user: { email: member.email, password: "a-long-password" } }

      expect(response).not_to redirect_to("/year_in_review/2025")
    end

    it "has no other formats" do
      cohort.update!(released_at: Time.current)

      get "/year_in_review/2025/community.json"

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "meta tags" do
    it "describes the page with the headline numbers and an absolute image" do
      cohort.update!(year: 2026, cutoff_on: Date.new(2027))

      get "/year_in_review/2026/community"

      expect(meta("og:title")).to eq("FPC 2026 in ink: the community's Year in Review")
      expect(meta("og:description")).to eq(
        "In 2026, 2,712 members were busy on FPC and logged 43,908 fills with 5,416 different " \
          "inks. Most filled ink: Grape Ink. The community's year in ink on Fountain Pen Companion."
      )
      expect(meta("description")).to eq(meta("og:description"))
      expect(meta("og:url")).to eq("http://www.example.com/year_in_review/2026/community")
      expect(meta("og:image")).to eq("http://www.example.com/images/year_in_review/community.png")
      expect(meta("og:image:alt")).to eq("FPC in ink: the community's Year in Review")
      expect(meta("twitter:card")).to eq("summary_large_image")
      expect(Rails.public_path.join("images/year_in_review/community.png")).to be_file
    end

    it "shows the year's community image once the rollout stored it" do
      cohort.update!(community_image_url: "https://fpc.nyc3.cdn.digitaloceanspaces.com/c.png")

      get "/year_in_review/2025/community"

      expect(meta("og:image")).to eq("https://fpc.nyc3.cdn.digitaloceanspaces.com/c.png")
      expect(meta("og:image:width")).to eq("1200")
      expect(meta("og:image:height")).to eq("630")
    end
  end
end
