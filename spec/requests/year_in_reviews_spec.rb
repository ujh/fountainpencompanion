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

  def share_preview
    Nokogiri.HTML(response.body).at_css("[data-share='preview'] img[data-share='image']")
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
      expect(share_preview).to be_present
    end

    it "shows the released year to its members without the notice" do
      recap_for
      cohort.update!(released_at: Time.current)
      sign_in(user)

      get "/year_in_review/2025"

      expect(response).to be_successful
      expect(page_text).not_to include("Not released yet")
      expect(share_preview).to be_present
    end

    it "sends logged out visitors of a released year to the log in page" do
      cohort.update!(released_at: Time.current)

      get "/year_in_review/2025"

      expect(response).to redirect_to("/users/sign_in")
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
      expect(share_preview).to be_present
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

    it "links to the community's blog post once it is published" do
      cohort
      sign_in(user)
      get "/year_in_review/2025"
      expect(Nokogiri.HTML(response.body).at_css(".fpc-yir-teaser a")).to be_nil

      post = create(:blog_post, published_at: Time.current)
      cohort.update!(blog_post: post)
      get "/year_in_review/2025"

      link = Nokogiri.HTML(response.body).at_css(".fpc-yir-teaser a")
      expect([link.text, link["href"]]).to eq(
        ["See the community's 2025", "/blog/#{post.to_param}"]
      )
    end

    it "does not link to a blog post that is not published" do
      cohort.update!(blog_post: create(:blog_post, published_at: nil))
      sign_in(user)

      get "/year_in_review/2025"

      expect(Nokogiri.HTML(response.body).at_css(".fpc-yir-teaser a")).to be_nil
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

  describe "page" do
    it "shows the member's share image and a button to share it, and nothing of the recap" do
      user.update!(name: "Ink Fan")
      recap_for(
        share_data: {
          "sections" => {
            "your_year" => [recap_card("fills", "fills" => 45, "inks" => 6)]
          },
          "favourite_pen" => recap_pen("Lamy Safari")
        }
      )
      sign_in(user)

      get "/year_in_review/2025"

      document = Nokogiri.HTML(response.body)
      expect(share_card_svg_text(response.body)).to include("by Ink Fan", "Lamy Safari")
      expect(document.css("#content form button").map(&:text)).to eq(["Share"])
      expect(document.css("#content input[type='checkbox'], [data-card], [data-tip]")).to be_empty
      expect(document.css("#content h2").map(&:text)).to eq(["Your 2025 in ink"])
    end
  end

  describe "meta tags" do
    def meta(property)
      Nokogiri
        .HTML(response.body)
        .at_css("meta[property='#{property}'], meta[name='#{property}']")
        &.[]("content")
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

  describe "query budget" do
    it "reads the stored recap with a fixed number of queries, whatever it holds" do
      sign_in(user)
      intro_only = {
        "your_year" => [recap_card("intro", "member_since" => 2017, "member_year" => 9)]
      }
      small =
        recap_for(data: recap_data(sections: intro_only), share_data: { "sections" => intro_only })
      get "/year_in_review/2025"
      small_queries = sql_queries { get "/year_in_review/2025" }

      inks = create_list(:collected_ink, 3, user:)
      share_sections = every_card_sections.deep_dup
      cards = share_sections.values.flatten.index_by { |card| card["type"] }
      cards["favourites"]["values"]["ink"]["collected_ink_id"] = inks[0].id
      cards["inks_in_community"]["values"]["most_shared"]["collected_ink_id"] = inks[1].id
      cards["inks_in_community"]["values"]["rarest"]["collected_ink_id"] = inks[2].id
      small.update!(
        data: recap_data,
        share_data: {
          "sections" => share_sections,
          "favourite_pen" => recap_pen("Lamy Safari")
        }
      )
      full_queries = sql_queries { get "/year_in_review/2025" }

      expect(full_queries.size).to eq(small_queries.size + 1)
      expect(full_queries.size).to be <= 6
      share_check, others = full_queries.partition { |sql| sql.include?("collected_inks") }
      expect(share_check.size).to eq(1)
      expect(others.grep(/currently_inked|usage_records|collected_pens/)).to be_empty
      expect(share_card_svg_text(response.body)).to include("Favourite Ink", "Lamy Safari")
    end
  end
end
