require "rails_helper"

describe "Year in Review" do
  include SqlQueryHelpers
  include YearInReviewRecapData
  include YearInReviewHelpers

  let(:cohort) do
    create(
      :year_in_review_cohort,
      :released,
      year: 2025,
      community: {
        "hero" => {
          "active_members" => 2712,
          "fills" => 43_908,
          "distinct_inks_filled" => 5416
        }
      }
    )
  end
  let(:user) { create(:user) }

  def recap_for(member = user, data: recap_data, cohort: self.cohort, **attributes)
    create(:year_in_review, user: member, cohort:, profile: "P1", data:, **attributes)
  end

  def text_of(node)
    node.xpath(".//text()").map(&:text).join(" ").squish.gsub(%r{ (?=[,.;)])}, "").gsub("( ", "(")
  end

  def page_text
    text_of(Nokogiri.HTML(response.body).at_css("#content"))
  end

  def cards(type)
    Nokogiri.HTML(response.body).css("[data-card='#{type}']")
  end

  def card_text(type)
    cards(type).map { |card| text_of(card) }.join(" | ")
  end

  describe "release gate" do
    let(:cohort) { create(:year_in_review_cohort, year: 2025) }

    it "hides an unreleased year from members, even with a recap" do
      recap_for
      sign_in(user)

      get "/year_in_review/2025"

      expect(response).to have_http_status(:not_found)
    end

    it "hides an unreleased year from logged out visitors" do
      cohort

      get "/year_in_review/2025"

      expect(response).to have_http_status(:not_found)
    end

    it "shows an unreleased year to admins with a notice" do
      admin = create(:user, :admin)
      recap_for(admin)
      sign_in(admin)

      get "/year_in_review/2025"

      expect(response).to be_successful
      expect(page_text).to include("Not released yet: only admins can see the 2025 Year in Review.")
      expect(cards("intro")).to be_present
    end

    it "shows the released year to its members without the notice" do
      recap_for
      cohort.update!(released_at: Time.current)
      sign_in(user)

      get "/year_in_review/2025"

      expect(response).to be_successful
      expect(page_text).not_to include("Not released yet")
      expect(page_text).to include("Only you can see this page.")
    end

    it "sends logged out visitors of a released year to the community page" do
      cohort.update!(released_at: Time.current)

      get "/year_in_review/2025"

      expect(response).to redirect_to("/year_in_review/2025/community")
    end

    it "brings a member back to their recap when they log in after the redirect" do
      cohort.update!(released_at: Time.current)
      member = create(:user, password: "a-long-password")
      recap_for(member)

      get "/year_in_review/2025"
      follow_redirect!
      post "/users/sign_in", params: { user: { email: member.email, password: "a-long-password" } }
      follow_redirect!

      expect(response).to be_successful
      expect(request.path).to eq("/year_in_review/2025")
      expect(page_text).to include("Only you can see this page.")
    end

    it "returns not found for a year without a cohort, also for admins" do
      cohort
      sign_in(create(:user, :admin))

      get "/year_in_review/2024"

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "without a recap" do
    it "shows a friendly page with the community numbers and no tips" do
      cohort
      sign_in(user)

      get "/year_in_review/2025"

      expect(response).to be_successful
      expect(page_text).to include("Not enough ink this year")
      expect(page_text).to include(
        "In 2025, 2,712 members were busy on FPC and logged 43,908 fills with 5,416 different inks."
      )
      expect(page_text).not_to include("Features to try")
      expect(response.body).not_to include("data-card")
    end

    it "links to the community page" do
      cohort
      sign_in(user)

      get "/year_in_review/2025"

      link = Nokogiri.HTML(response.body).at_css(".fpc-yir-teaser a")
      expect([link.text, link["href"]]).to eq(
        ["See the community's 2025", "/year_in_review/2025/community"]
      )
    end

    it "shows the community link when the community has no numbers" do
      cohort.update!(community: {})
      sign_in(user)

      get "/year_in_review/2025"

      expect(page_text).not_to include("members were busy")
      expect(Nokogiri.HTML(response.body).at_css(".fpc-yir-teaser a")["href"]).to eq(
        "/year_in_review/2025/community"
      )
    end

    it "never shows another member's recap or the member's recap of another year" do
      recap_for(create(:user))
      recap_for(cohort: create(:year_in_review_cohort, :released, year: 2024))
      sign_in(user)

      get "/year_in_review/2025"

      expect(page_text).to include("Not enough ink this year")
      expect(response.body).not_to include("data-card")
    end
  end

  describe "cards" do
    before { sign_in(user) }

    it "renders every card type" do
      recap_for

      get "/year_in_review/2025"

      expect(response).to be_successful
      YearInReviewsHelper::YEAR_IN_REVIEW_CARD_PARTIALS.each_key do |type|
        expect(cards(type)).to be_present, "#{type} is missing"
      end
    end

    it "words every card with formatted numbers" do
      recap_for

      get "/year_in_review/2025"

      expect(card_text("intro")).to include("Member since 2017: this was your 9th year with FPC.")
      expect(card_text("days_with_ink")).to include("You were busy with ink on 1,234 days")
      expect(cards("days_with_ink").css(".fpc-yir-months__bar").map { |bar| bar["style"] }).to eq(
        [
          "height: 100%",
          "height: 0%",
          *[5, 1, 2, 3, 4, 5, 6, 7, 8, 9].map do |days|
            "height: #{[(days * 100.0 / 31).round, 4].max}%"
          end
        ]
      )
      expect(card_text("fills")).to include(
        "2,345 fills",
        "37 different inks",
        "36 pens inked up",
        "54 pen and ink pairings",
        "38 refills"
      )
      expect(card_text("favourites")).to include(
        "Favourite Ink filled 7 times",
        "Busiest Pen filled 8 times"
      )
      expect(card_text("writing_days")).to include(
        "358 days with writing",
        "Longest streak: 79 days in a row",
        "1,279 usage records",
        "Pairing Ink in Pairing Pen, on 174 days"
      )
      expect(card_text("finished_and_retired")).to include(
        "35 samples finished",
        "4 bottles retired",
        "2 other inks archived",
        "3 pens rehomed",
        "52 pens cleaned"
      )
      expect(card_text("suggester")).to include("6 times you asked")
      expect(card_text("collection")).to include(
        "At the end of 2025",
        "1,176 inks",
        "90 pens",
        "Inks: 1,105 bottles, 40 samples and 31 cartridges"
      )
      expect(card_text("added")).to include("12 inks", "21 pens", "Inks: 2 swabs and 10 other inks")
      expect(card_text("catalogued_so_far")).to include("30 inks", "5 pens", "Inks: 30 bottles")
      expect(card_text("palette")).to include(
        "Mostly blue (24%) and green (18%).",
        "174 coloured inks in 11 colour families"
      )
      expect(
        cards("palette").css(".fpc-yir-palette .fpc-yir-swatch").map { |swatch| swatch["style"] }
      ).to eq(["background-color: #f25957", "background-color: #2b672c"])
      expect(card_text("top_brand")).to include(
        "Top Brand Inc",
        "41 of your 63 inks, out of 14 brands in your collection."
      )
      expect(card_text("inks_in_community")).to include(
        "Shared Ink in 1,996 collections",
        "Rare Ink only in your collection"
      )
      expect(card_text("pens")).to include(
        "90 pens",
        "34 brands",
        "Fine 18",
        "Stubs, italics & co. 3"
      )
      expect(card_text("nib_mix")).to include("Extra fine 2", "Broad 1")
      expect(card_text("pens_in_community")).to include(
        "Popular Model in 2,194 collections",
        "Lonely Model only in your collection"
      )
      expect(card_text("still_with_you")).to include(
        "Oldest Ink",
        "In your collection since June 2017"
      )
      expect(card_text("milestone")).to include("Your 1,000th ink", "It was Milestone Ink")
      expect(card_text("reviews")).to include(
        "You added 9 reviews to FPC for 8 inks. For 2 inks yours was the very first. Thank you!",
        "Your reviews were loved 5 times."
      )
      expect(card_text("catalogue")).to include(
        "18 pages improved",
        "You wrote 9 ink descriptions (7 were the first ever)",
        "You wrote 1 brand description (the first one ever)",
        "You fixed 3 ink names",
        "You cleaned up the colours of 5 inks",
        "These inks sit in 1,156 other members' collections, so your work is seen."
      )
      expect(card_text("first_on_fpc")).to include(
        "You were the first to add 4 inks to FPC; 37 members have added them since.",
        "First Ink 30 members since"
      )
      expect(card_text("loves_and_reports")).to include(
        "You loved 11 reviews",
        "You reported 2 problems"
      )
      expect(card_text("contributor")).to include(
        "You're one of 1,274 members who made FPC better in 2025."
      )
      expect(card_text("ranking")).to include(
        "Top 10% of FPC members who log fills for the number of fills",
        "Top 25% of FPC members who log fills for the number of different inks filled",
        "Top 1% of FPC members who track writing days for the number of writing days"
      )
      expect(page_text).not_to match(/#\d+ of|rank \d/i)
    end

    it "words the welcome of a new member" do
      intro =
        recap_card(
          "intro",
          "member_since" => 2025,
          "member_year" => 1,
          "new_member" => true,
          "joined_month" => 8,
          "new_members" => 1568
        )
      recap_for(data: recap_data(sections: { "your_year" => [intro] }))

      get "/year_in_review/2025"

      expect(card_text("intro")).to include(
        "Welcome to FPC!",
        "You joined in August 2025, one of 1,568 new members this year."
      )
    end

    it "words the parts that depend on which values are stored" do
      sections = {
        "your_year" => [
          recap_card(
            "writing_days",
            "days" => 12,
            "longest_streak" => 3,
            "records" => 12,
            "top_pairing" => {
              "ink" => recap_ink("Only Ink"),
              "days" => 1
            }
          )
        ],
        "collection" => [
          recap_card("milestone", "count" => 10),
          recap_card(
            "pens_in_community",
            "most_shared" => {
              "name" => "Brandname",
              "owners" => 3,
              "kind" => "brand"
            }
          ),
          recap_card(
            "still_with_you",
            "item" => "pen",
            "since" => "2019-01-01",
            **recap_pen("Old Pen")
          )
        ],
        "contributions" => [
          recap_card("reviews", "submitted" => 1),
          recap_card("first_on_fpc", "inks" => 1)
        ]
      }
      recap_for(data: recap_data(sections:))

      get "/year_in_review/2025"

      expect(card_text("writing_days")).to include("Only Ink, on 1 day")
      expect(card_text("milestone")).to include(
        "Your 10th ink",
        "You passed 10 inks on FPC this year."
      )
      expect(card_text("pens_in_community")).to include("Pens by Brandname in 3 collections")
      expect(card_text("still_with_you")).to include("Old Pen", "since January 2019")
      expect(card_text("reviews")).to include("You submitted 1 review to FPC. Thank you!")
      expect(card_text("first_on_fpc")).to include("You were the first to add 1 ink to FPC.")
    end

    it "words the catalogue card of edits outside the named kinds without an empty list" do
      catalogue = recap_card("catalogue", "items" => 4)
      recap_for(data: recap_data(sections: { "contributions" => [catalogue] }))

      get "/year_in_review/2025"

      expect(card_text("catalogue")).to eq(
        "Ink & brand pages 4 pages improved You improved 4 ink or brand pages on FPC."
      )
      expect(cards("catalogue").css("ul")).to be_empty
    end

    it "shows the sections in a fixed order, whatever order the data has" do
      recap_for(data: recap_data(sections: every_card_sections.to_a.reverse.to_h))

      get "/year_in_review/2025"

      sections =
        Nokogiri.HTML(response.body).css("[data-section]").map { |section| section["data-section"] }
      expect(sections).to eq(%w[your_year collection contributions rankings discover share])
    end

    it "leaves out unknown card types, unknown sections and empty sections" do
      sections = {
        "your_year" => [
          recap_card("intro", "member_since" => 2017, "member_year" => 9),
          recap_card("retired_card", "count" => 3)
        ],
        "collection" => [],
        "mystery" => [recap_card("intro", "member_since" => 2017, "member_year" => 9)]
      }
      recap_for(data: recap_data(sections:))

      get "/year_in_review/2025"

      expect(response).to be_successful
      expect(response.body).not_to include("retired_card")
      expect(cards("intro").size).to eq(1)
      sections =
        Nokogiri.HTML(response.body).css("[data-section]").map { |section| section["data-section"] }
      expect(sections).to eq(%w[your_year discover share])
      expect(page_text).not_to include("Your collection", "Rankings")
    end

    it "escapes the names members typed" do
      name = "<script>alert(1)</script> & Co"
      sections = {
        "your_year" => [
          recap_card(
            "favourites",
            "ink" => recap_ink(name, "fills" => 2),
            "pen" => recap_pen(name, "fills" => 2)
          )
        ],
        "collection" => [
          recap_card("top_brand", "brand" => name, "inks" => 3, "total_inks" => 3, "brands" => 1)
        ]
      }
      discover = [YearInReview::Tip.build("usage_logging", pen: name, fills: 3).as_json]
      recap_for(data: recap_data(sections:, discover:))

      get "/year_in_review/2025"

      expect(response.body).not_to include("<script>alert(1)</script>")
      expect(response.body.scan("&lt;script&gt;alert(1)&lt;/script&gt; &amp; Co").size).to eq(4)
    end

    it "drops swatches whose colour is not a hex colour" do
      sections = {
        "collection" => [
          recap_card(
            "palette",
            "swatches" => [
              { "hex" => "red; background-image: url(https://example.com/x)" },
              { "hex" => "#abcdef" }
            ],
            "coloured_inks" => 2
          )
        ]
      }
      recap_for(data: recap_data(sections:))

      get "/year_in_review/2025"

      expect(response.body).not_to include("example.com/x")
      expect(cards("palette").css(".fpc-yir-swatch").map { |swatch| swatch["style"] }).to eq(
        ["background-color: #abcdef"]
      )
    end

    it "marks the member's private inks as private" do
      sections = {
        "collection" => [
          recap_card(
            "inks_in_community",
            "most_shared" => recap_ink("Public Ink", "owners" => 5),
            "rarest" => recap_ink("Secret Ink", "private" => true, "owners" => 1)
          )
        ]
      }
      recap_for(data: recap_data(sections:))

      get "/year_in_review/2025"

      inks = cards("inks_in_community").css(".fpc-yir-ink")
      expect(
        inks.map do |ink|
          [ink.at_css(".fpc-yir-ink__name").text, ink.at_css(".fpc-yir-private").present?]
        end
      ).to eq([["Public Ink", false], ["Secret Ink", true]])
      expect(inks.at_css(".fpc-yir-private")["title"]).to eq(
        "Private ink: only its owner sees its name"
      )
    end

    it "renders a recap built from a member's data" do
      cohort.update!(year: 2026, cutoff_on: Date.new(2027))
      member = user
      member.update!(created_at: Time.utc(2020))
      ink = old_ink(member, brand_name: "Built Brand", ink_name: "Built Ink", color: "#336699")
      pen = old_pen(member, brand: "Built", model: "Pen", nib: "F")
      fills = Array.new(3) { |day| fill(member, ink:, pen:, on: Date.new(2026, 3, day + 1)) }
      10.times { |day| use(fills.first, on: Date.new(2026, 4, day + 1)) }
      add_ink(member, brand_name: "Built Brand", ink_name: "New Ink")
      run_suggester(member)
      recap = YearInReview::Build.new(user: member, cohort:).perform

      get "/year_in_review/2026"

      expect(response).to be_successful
      types = recap.data["sections"].values.flatten.map { |card| card["type"] }.uniq
      expect(types).to include(
        "intro",
        "fills",
        "favourites",
        "writing_days",
        "suggester",
        "palette"
      )
      types.each { |type| expect(cards(type)).to be_present, "#{type} is missing" }
      expect(page_text).to include("Built Brand Built Ink", "Built Pen")
    end
  end

  describe "rankings" do
    before { sign_in(user) }

    def document
      Nokogiri.HTML(response.body)
    end

    it "points from the rankings to the account page, where members can hide them" do
      recap_for

      get "/year_in_review/2025"

      rankings = document.at_css("[data-section='rankings']")
      expect(text_of(rankings)).to include(
        "You can hide your rankings, here and on your share card"
      )
      expect(rankings.at_css(".fpc-yir__section-note a")["href"]).to eq(
        "/account#year-in-review-rankings"
      )
      expect(cards("ranking").size).to eq(3)
      expect(document.at_css("[data-section='rankings-hidden']")).to be_nil
    end

    it "hides the rankings of a member who turned them off, with a way back" do
      user.update!(preferences: { "year_in_review_rankings" => false })
      recap_for

      get "/year_in_review/2025"

      expect(cards("ranking")).to be_empty
      expect(document.at_css("[data-section='rankings']")).to be_nil
      expect(page_text).not_to include("Top 10%", "Top 25%", "Top 1%")
      hidden = document.at_css("[data-section='rankings-hidden']")
      expect(text_of(hidden)).to eq(
        "Your rankings are hidden. Show them again on your account page."
      )
      expect(hidden.at_css("a")["href"]).to eq("/account#year-in-review-rankings")
      expect(cards("fills")).to be_present
    end

    it "says nothing about hidden rankings when the recap has none" do
      user.update!(preferences: { "year_in_review_rankings" => false })
      recap_for(data: recap_data(sections: every_card_sections.except("rankings")))

      get "/year_in_review/2025"

      expect(document.at_css("[data-section='rankings-hidden']")).to be_nil
      expect(document.at_css("[data-section='rankings']")).to be_nil
    end
  end

  describe "community link and meta tags" do
    def meta(property)
      Nokogiri
        .HTML(response.body)
        .at_css("meta[property='#{property}'], meta[name='#{property}']")
        &.[]("content")
    end

    it "links the recap to the community page" do
      recap_for
      sign_in(user)

      get "/year_in_review/2025"

      link = Nokogiri.HTML(response.body).at_css("[data-link='community'] a")
      expect([link.text, link["href"]]).to eq(
        ["See the community's 2025", "/year_in_review/2025/community"]
      )
    end

    it "describes the private page without personal data" do
      user.update!(name: "Private Person")
      recap_for
      sign_in(user)

      get "/year_in_review/2025"

      head = Nokogiri.HTML(response.body).at_css("head").to_html
      expect(meta("og:title")).to eq("Year in Review 2025 on Fountain Pen Companion")
      expect(meta("og:description")).to start_with("Members' 2025 in ink on Fountain Pen Companion")
      expect(meta("og:url")).to eq("http://www.example.com/year_in_review/2025")
      expect(meta("og:image")).to eq("http://www.example.com/images/year_in_review/community.png")
      expect(meta("twitter:card")).to eq("summary_large_image")
      expect(head).not_to include("Private Person", "2,345", "Favourite Ink")
    end

    it "describes the page without a recap the same way" do
      cohort
      sign_in(user)

      get "/year_in_review/2025"

      expect(meta("og:title")).to eq("Year in Review 2025 on Fountain Pen Companion")
      expect(meta("og:image")).to eq("http://www.example.com/images/year_in_review/community.png")
    end

    it "previews both pages with the year's stored community card once there is one" do
      cohort.update!(
        community_image_url: "https://cdn.example.com/year-in-review/2025/community-1.png"
      )
      sign_in(user)

      get "/year_in_review/2025"
      expect(meta("og:image")).to eq("https://cdn.example.com/year-in-review/2025/community-1.png")

      recap_for
      get "/year_in_review/2025"
      expect(meta("og:image")).to eq("https://cdn.example.com/year-in-review/2025/community-1.png")
    end
  end

  describe "Features to try" do
    before { sign_in(user) }

    def stored_tips(*keys)
      keys.map { |key| YearInReview::Tip.build(key, key == "tags" ? { inks: 25 } : {}).as_json }
    end

    it "shows three tips and the rest behind more ideas" do
      old_ink(user)
      recap_for(
        data: recap_data(discover: stored_tips("add_pens", "tags", "public_name", "dashboard"))
      )

      get "/year_in_review/2025"

      document = Nokogiri.HTML(response.body)
      shown =
        document.css(".fpc-yir-tips > .fpc-yir__cards [data-tip]").map { |tip| tip["data-tip"] }
      more = document.css(".fpc-yir-tips details [data-tip]").map { |tip| tip["data-tip"] }
      expect(shown).to eq(%w[add_pens public_name tags])
      expect(more).to eq(%w[dashboard])
      expect(document.at_css(".fpc-yir-tips details summary").text).to eq("More ideas")
      expect(page_text).to include("25 inks is a lot to scroll through.")
    end

    it "drops a tip once the member used its feature" do
      old_ink(user)
      recap_for(data: recap_data(discover: stored_tips("add_pens", "dashboard")))
      get "/year_in_review/2025"
      expect(page_text).to include("Add your pens")

      old_pen(user)
      get "/year_in_review/2025"

      expect(page_text).not_to include("Add your pens")
      expect(page_text).to include("Make the dashboard yours")
    end

    it "shows what's new once every tip was used" do
      recap_for(data: recap_data(discover: []))

      get "/year_in_review/2025"

      expect(page_text).to include("You've explored everything", "Here is what's new")
      expect(Nokogiri.HTML(response.body).at_css("[data-tip='empty_state'] a")["href"]).to eq(
        brands_path
      )
    end
  end

  describe "query budget" do
    def document_text_of_preview
      Nokogiri.HTML(response.body).at_css("[data-share='preview']").text
    end

    it "reads the stored recap with a fixed number of queries, whatever it holds" do
      sign_in(user)
      tips =
        %w[add_pens tags clean_pen].map do |key|
          YearInReview::Tip.build(key, key == "tags" ? { inks: 25 } : {}).as_json
        end
      intro_only = {
        "your_year" => [recap_card("intro", "member_since" => 2017, "member_year" => 9)]
      }
      small =
        recap_for(
          data: recap_data(sections: intro_only, discover: tips),
          share_data: {
            "sections" => intro_only
          }
        )
      get "/year_in_review/2025"
      small_queries = sql_queries { get "/year_in_review/2025" }

      inks = create_list(:collected_ink, 3, user:)
      share_sections = every_card_sections.deep_dup
      cards = share_sections.values.flatten.index_by { |card| card["type"] }
      cards["favourites"]["values"]["ink"]["collected_ink_id"] = inks[0].id
      cards["inks_in_community"]["values"]["most_shared"]["collected_ink_id"] = inks[1].id
      cards["inks_in_community"]["values"]["rarest"]["collected_ink_id"] = inks[2].id
      small.update!(
        data: recap_data(discover: tips),
        share_data: {
          "sections" => share_sections,
          "favourite_pen" => recap_pen("Lamy Safari")
        }
      )
      full_queries = sql_queries { get "/year_in_review/2025" }

      expect(full_queries.size).to eq(small_queries.size + 1)
      expect(full_queries.size).to be <= 7
      tip_checks, others = full_queries.partition { |sql| sql.start_with?("SELECT EXISTS") }
      expect(tip_checks.size).to eq(1)
      share_check, others = others.partition { |sql| sql.include?("collected_inks") }
      expect(share_check.size).to eq(1)
      expect(others.grep(/currently_inked|usage_records|collected_pens/)).to be_empty
      expect(document_text_of_preview).to include("Shared Ink", "Rare Ink", "Favourite Ink")
    end
  end
end
