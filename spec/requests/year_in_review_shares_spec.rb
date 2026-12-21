require "rails_helper"
require "active_record/testing/query_assertions"

describe "Year in Review sharing" do
  include RSpec::Rails::MinitestAssertionAdapter
  include ActiveRecord::Assertions::QueryAssertions
  include YearInReviewRecapData
  include YearInReviewHelpers

  let(:cohort) { create(:year_in_review_cohort, :released, year: 2025) }
  let(:user) { create(:user, name: "Ink Fan") }
  let(:ink) { create(:collected_ink, user:, brand_name: "Diamine", ink_name: "Shared Blue") }

  def share_sections
    {
      "your_year" => [
        recap_card("intro", "member_since" => 2017, "member_year" => 9, "new_member" => false),
        recap_card("days_with_ink", "days" => 123, "by_month" => [1] * 12),
        recap_card("fills", "fills" => 45, "inks" => 6),
        recap_card(
          "favourites",
          "ink" => recap_ink("Diamine Shared Blue", "collected_ink_id" => ink.id, "fills" => 9)
        )
      ],
      "rankings" => [recap_card("ranking", "metric" => "fills", "bucket" => 10)]
    }
  end

  def share_data(favourite_pen: recap_pen("Lamy Safari"))
    {
      "schema_version" => 1,
      "year" => 2025,
      "new_member" => false,
      "sections" => share_sections
    }.merge(favourite_pen ? { "favourite_pen" => favourite_pen } : {})
  end

  def recap_for(member = user, **attributes)
    create(
      :year_in_review,
      user: member,
      cohort:,
      data:
        recap_data(
          sections: {
            "your_year" => [recap_card("suggester", "runs" => 77)]
          },
          discover: [YearInReview::Tip.build("add_pens", {}).as_json]
        ),
      share_data: share_data,
      **attributes
    )
  end

  def published_recap(member = user, **attributes)
    recap_for(member, **attributes).tap do |recap|
      YearInReview::UpdateShare.new(recap, published: true).perform
    end
  end

  def store_images(recap)
    RefreshYearInReviewShareImages.new.perform(recap.id)
    recap.reload
  end

  def document
    Nokogiri.HTML(response.body)
  end

  def page_text
    document.at_css("#content").text.squish
  end

  def meta(property)
    document.at_css("meta[property='#{property}'], meta[name='#{property}']")&.[]("content")
  end

  def svg
    Nokogiri.XML(response.body, &:strict)
  end

  def svg_text
    svg.xpath("//text()").map(&:text).join(" ").squish
  end

  describe "publishing and options" do
    it "publishes the member's recap and sends them back to the share step" do
      recap = recap_for
      sign_in(user)

      patch "/year_in_review/2025/share", params: { share: { published: "1", pen: "1", name: "0" } }

      expect(response).to redirect_to("/year_in_review/2025#year-in-review-share")
      expect(recap.reload.share_token).to be_present
      expect(recap.published_at).to be_present
      follow_redirect!
      expect(document.at_css("main").text.squish).to include("Your share card is saved.")
      expect(document.at_css("#year-in-review-share-url")["value"]).to eq(
        "http://www.example.com/y/#{recap.share_token}"
      )
    end

    it "saves the options from the form, cast to booleans" do
      recap = recap_for
      sign_in(user)

      patch "/year_in_review/2025/share", params: { share: { pen: "0", name: "1" } }

      expect(recap.reload.share_options).to eq("pen" => false, "name" => true)
      expect(recap.share_token).to be_nil
    end

    it "keeps the link when the options change while published" do
      recap = published_recap
      token = recap.reload.share_token
      sign_in(user)

      patch "/year_in_review/2025/share", params: { share: { pen: "0", name: "0" } }

      expect(recap.reload.share_token).to eq(token)
    end

    it "stops sharing, so the old link no longer works" do
      recap = published_recap
      token = recap.reload.share_token
      sign_in(user)

      delete "/year_in_review/2025/share"

      expect(response).to redirect_to("/year_in_review/2025#year-in-review-share")
      expect(recap.reload.share_token).to be_nil
      expect(recap.published_at).to be_nil
      get "/y/#{token}"
      expect(response).to have_http_status(:not_found)
    end

    it "issues a new link when publishing again, and the old one stays dead" do
      recap = published_recap
      old_token = recap.reload.share_token
      sign_in(user)
      delete "/year_in_review/2025/share"

      patch "/year_in_review/2025/share", params: { share: { published: "1" } }

      new_token = recap.reload.share_token
      expect(new_token).to be_present
      expect(new_token).not_to eq(old_token)
      get "/y/#{old_token}"
      expect(response).to have_http_status(:not_found)
      get "/y/#{new_token}"
      expect(response).to be_successful
    end

    it "only ever changes the signed-in member's own recap" do
      recap = recap_for
      other = create(:user)
      other_recap = recap_for(other)
      sign_in(other)

      patch "/year_in_review/2025/share",
            params: {
              share: {
                published: "1",
                name: "1"
              },
              user_id: user.id,
              id: recap.id
            }

      expect(recap.reload.share_token).to be_nil
      expect(recap.share_options).to eq("pen" => true, "name" => false)
      expect(other_recap.reload.share_token).to be_present
    end

    it "ignores a share parameter that is not a set of choices" do
      recap = recap_for(share_options: { "pen" => false, "name" => true })
      sign_in(user)

      ["1", %w[published]].each do |share|
        patch "/year_in_review/2025/share", params: { share: }

        expect(response).to redirect_to("/year_in_review/2025#year-in-review-share")
        expect(recap.reload.share_options).to eq("pen" => false, "name" => true)
        expect(recap.share_token).to be_nil
      end
    end

    it "tells the member when the share card could not be saved" do
      recap_for
      sign_in(user)
      allow(YearInReview::UpdateShare).to receive(:new).and_return(
        instance_double(YearInReview::UpdateShare, perform: false)
      )

      patch "/year_in_review/2025/share", params: { share: { published: "1" } }
      follow_redirect!

      expect(document.at_css("main").text.squish).to include(
        "Your share card could not be saved. Please try again."
      )
    end

    it "returns not found for a member without a recap of the year" do
      recap_for
      sign_in(create(:user))

      patch "/year_in_review/2025/share", params: { share: { published: "1" } }

      expect(response).to have_http_status(:not_found)
    end

    it "sends logged out visitors to the log in page" do
      recap = recap_for

      patch "/year_in_review/2025/share", params: { share: { published: "1" } }
      expect(response).to redirect_to("/users/sign_in")

      delete "/year_in_review/2025/share"
      expect(response).to redirect_to("/users/sign_in")
      expect(recap.reload.share_token).to be_nil
    end

    it "returns not found before the release, except for admins" do
      cohort.update!(released_at: nil)
      recap = recap_for
      sign_in(user)

      patch "/year_in_review/2025/share", params: { share: { published: "1" } }

      expect(response).to have_http_status(:not_found)
      expect(recap.reload.share_token).to be_nil

      admin = create(:user, :admin)
      admin_recap = recap_for(admin)
      sign_in(admin)
      patch "/year_in_review/2025/share", params: { share: { published: "1" } }
      expect(admin_recap.reload.share_token).to be_present
    end
  end

  describe "share step on the private page" do
    before { sign_in(user) }

    it "offers to publish with the pen on and the name off, and previews the card" do
      recap_for

      get "/year_in_review/2025"

      step = document.at_css("[data-section='share']")
      expect(step.at_css("input[type=checkbox][name='share[pen]']")["checked"]).to eq("checked")
      expect(step.at_css("input[type=checkbox][name='share[name]']")["checked"]).to be_nil
      expect(step.text.squish).to include("Show my favourite pen (Lamy Safari)")
      expect(step.text.squish).to include("Show my name (Ink Fan)")
      expect(step.at_css("button[name='share[published]'][value='1']").text).to eq("Publish")
      expect(step.at_css("[data-share='published']")).to be_nil
      preview = step.at_css("[data-share='preview']")
      expect(preview.text.squish).to include("Diamine Shared Blue", "Favourite pen: Lamy Safari")
      expect(preview.text.squish).not_to include("Ink Fan")
      expect(preview.css("[data-card]").map { _1["data-card"] }).to eq(
        %w[intro days_with_ink fills favourites ranking]
      )
    end

    it "previews the name and leaves out the pen as chosen" do
      recap_for(share_options: { "pen" => false, "name" => true })

      get "/year_in_review/2025"

      preview = document.at_css("[data-share='preview']").text.squish
      expect(preview).to include("Shared by Ink Fan")
      expect(preview).not_to include("Lamy Safari")
    end

    it "explains that members without a name show up as Anonymous" do
      user.update!(name: "")
      recap_for

      get "/year_in_review/2025"

      text = document.at_css("[data-section='share']").text.squish
      expect(text).to include("Show my name (Anonymous)")
      expect(text).to include("you show up as Anonymous")
      expect(document.at_css("[data-section='share'] .form-text a")["href"]).to eq("/account")
    end

    it "has no pen toggle without a favourite pen" do
      recap_for(share_data: share_data(favourite_pen: nil))

      get "/year_in_review/2025"

      expect(document.at_css("input[name='share[pen]']")).to be_nil
    end

    it "shows the link, share links and a stop button once published" do
      recap = published_recap.reload
      url = "http://www.example.com/y/#{recap.share_token}"

      get "/year_in_review/2025"

      published = document.at_css("[data-share='published']")
      expect(published.at_css("#year-in-review-share-url")["value"]).to eq(url)
      expect(published.at_css("[data-copy-target='year-in-review-share-url']")).to be_present
      links = published.css("[data-share='links'] a").to_h { |link| [link.text, link["href"]] }
      expect(links.keys).to eq(
        ["Open the share page", "Share on X", "Share on Bluesky", "Share on Reddit"]
      )
      expect(links["Open the share page"]).to eq(url)
      text = "My 2025 in ink on Fountain Pen Companion: 123 days with ink and 45 fills"
      expect(links["Share on X"]).to eq(
        "https://twitter.com/intent/tweet?#{{ text:, url: }.to_query}"
      )
      expect(links["Share on Bluesky"]).to eq(
        "https://bsky.app/intent/compose?#{{ text: "#{text} #{url}" }.to_query}"
      )
      expect(links["Share on Reddit"]).to eq(
        "https://www.reddit.com/submit?#{{ url:, title: text }.to_query}"
      )
      expect(published.at_css("#year-in-review-share-text").text).to eq("#{text} #{url}")
      expect(
        published.at_css("form[action='/year_in_review/2025/share'] input[name=_method]")["value"]
      ).to eq("delete")
      expect(document.at_css("button[name='share[published]']")).to be_nil
    end

    it "says the image is being prepared until both images are stored" do
      published_recap

      get "/year_in_review/2025"

      published = document.at_css("[data-share='published']")
      expect(published.at_css("[data-share='preparing']").text.squish).to eq(
        "Your image is being prepared. Reload this page in a moment to download or share it."
      )
      expect(published.at_css("[data-share='images']")).to be_nil
      expect(document.at_css("[data-share-image]")).to be_nil
    end

    it "offers the stored images for download and sharing once they are stored" do
      stub_spaces
      recap = store_images(published_recap.reload)
      url = "http://www.example.com/y/#{recap.share_token}"

      get "/year_in_review/2025"

      expect(document.at_css("[data-share='preparing']")).to be_nil
      images = document.at_css("[data-share='published'] [data-share='images']")
      expect(images["hidden"]).to be_nil
      expect(images["data-share-text"]).to eq(
        "My 2025 in ink on Fountain Pen Companion: 123 days with ink and 45 fills"
      )
      expect(images["data-share-url"]).to eq(url)
      expect(
        images
          .css("[data-share-image]")
          .map do |element|
            [
              element.name,
              element.text.squish,
              element["data-share-image"],
              element["href"] || element["data-src"],
              element["download"] || element["data-filename"],
              !element["hidden"].nil?
            ]
          end
      ).to eq(
        [
          ["a", "Download image", "download", "/y/#{recap.share_token}.png", "fpc-2025.png", false],
          ["button", "Share image", "share", "/y/#{recap.share_token}.png", "fpc-2025.png", true],
          [
            "a",
            "Download story image",
            "download",
            "/y/#{recap.share_token}.png?size=story",
            "fpc-2025-story.png",
            false
          ],
          [
            "button",
            "Share story image",
            "share",
            "/y/#{recap.share_token}.png?size=story",
            "fpc-2025-story.png",
            true
          ]
        ]
      )
      expect(images.at_css("[data-share-image-status][role=status]")).to be_present
      expect(response.body).not_to include("cdn.digitaloceanspaces.com")
    end

    it "says the image is being prepared again after publishing anew, until the new images are stored" do
      stub_spaces
      recap = store_images(published_recap.reload)
      delete "/year_in_review/2025/share"
      patch "/year_in_review/2025/share", params: { share: { published: "1" } }
      expect(recap.reload.share_images.keys).to contain_exactly("landscape", "story", "run")

      get "/year_in_review/2025"

      expect(document.at_css("[data-share='preparing']")).to be_present
      expect(document.at_css("[data-share='images']")).to be_nil
    end

    it "offers no images before publishing" do
      recap_for

      get "/year_in_review/2025"

      expect(document.at_css("[data-share='images']")).to be_nil
      expect(document.at_css("[data-share-image]")).to be_nil
    end

    it "renders the images again whenever what they show changes" do
      recap = published_recap
      Sidekiq::Worker.clear_all
      jobs = -> { RefreshYearInReviewShareImages.jobs.map { _1["args"] }.uniq }

      user.update!(name: "Hidden Name")
      patch "/year_in_review/2025/share", params: { share: { name: "1" } }
      patch "/year_in_review/2025/share", params: { share: { pen: "0" } }
      put "/account", params: { user: { preferences: { year_in_review_rankings: "0" } } }
      ink.update!(private: true)

      expect(RefreshYearInReviewShareImages.jobs.size).to eq(5)
      expect(jobs.call).to eq([[recap.id]])
    end
  end

  describe "share page" do
    it "shows only the share data, without the private page's notes and tips" do
      recap = published_recap.reload

      get "/y/#{recap.share_token}"

      expect(response).to be_successful
      expect(document.css("[data-card]").map { _1["data-card"] }).to eq(
        %w[intro days_with_ink fills favourites ranking]
      )
      expect(page_text).to include("2025 in ink", "Diamine Shared Blue", "Top 10%")
      expect(page_text).not_to include("Only you can see this page", "Features to try")
      expect(response.body).not_to include("data-card=\"suggester\"")
    end

    describe "wording" do
      def every_variant_sections(ink_id)
        sections = every_card_sections.deep_dup
        sections["your_year"] << recap_card(
          "intro",
          "new_member" => true,
          "joined_month" => 4,
          "new_members" => 1568
        )
        sections["collection"] << recap_card("milestone", "count" => 500)
        sections["contributions"] += [
          recap_card("reviews", "submitted" => 1, "loves_received" => 2),
          recap_card("catalogue", "items" => 3)
        ]
        point_inks_at(sections, ink_id)
      end

      def point_inks_at(value, ink_id)
        case value
        when Hash
          value.to_h do |key, entry|
            [key, key == "collected_ink_id" ? ink_id : point_inks_at(entry, ink_id)]
          end
        when Array
          value.map { |entry| point_inks_at(entry, ink_id) }
        else
          value
        end
      end

      def every_variant_recap
        recap =
          create(
            :year_in_review,
            user:,
            cohort:,
            share_data: {
              "sections" => every_variant_sections(ink.id)
            }
          )
        YearInReview::UpdateShare.new(recap, published: true).perform
        recap.reload
      end

      def share_card_text
        document.at_css("[data-share-card]").xpath(".//text()").map(&:text).join(" ").squish
      end

      it "describes the member's year without addressing the visitor" do
        recap = every_variant_recap

        get "/y/#{recap.share_token}"

        expect(document.css("[data-share-card] [data-card]").map { _1["data-card"] }.uniq).to eq(
          YearInReviewsHelper::YEAR_IN_REVIEW_CARD_PARTIALS.keys - %w[pens_in_community]
        )
        expect(share_card_text).not_to match(/\byou(r|rs|'ve|'re|'d)?\b/i)
        expect(share_card_text).not_to include("Welcome to FPC")
        expect(document.css("[data-share-card] h2").map { _1.text.squish }).to eq(
          ["The year", "The collection", "Contributions", "Rankings"]
        )
        expect(share_card_text).to include(
          "Member since 2017: this was the 9th year with FPC. Here's how the year in ink went.",
          "New on FPC Joined FPC in April 2025, one of 1,568 new members this year. " \
            "A very first Year in Review.",
          "Busy with ink on 1,234 days this year.",
          "38 refills of a pairing tried before",
          "Most-filled ink",
          "Favourite pairing",
          "6 times asked The suggester helped pick what to ink next.",
          "At the end of 2025, the collection held:",
          "Added to FPC in 2025:",
          "Added to FPC since joining:",
          "41 of 63 inks, out of 14 brands in the collection.",
          "Inks in the community",
          "only in this collection",
          "Nibs",
          "Long-time companion",
          "In the collection since June 2017, and still going strong.",
          "1,000th ink It was",
          "500th ink Passed 500 inks on FPC this year.",
          "Added 9 reviews to FPC for 8 inks. For 2 inks it was the very first. " \
            "The reviews were loved 5 times.",
          "Submitted 1 review to FPC. The reviews were loved 2 times.",
          "Wrote 9 ink descriptions (7 were the first ever)",
          "Improved 3 ink or brand pages on FPC.",
          "First to add 4 inks to FPC",
          "Loved 11 reviews",
          "Reported 2 problems",
          "One of 1,274 members who made FPC better in 2025."
        )
      end

      it "previews the same wording on the member's private page" do
        recap = every_variant_recap
        sign_in(user)

        get "/year_in_review/#{recap.year}"

        preview = document.at_css("[data-share=preview]").text.squish
        expect(preview).not_to match(/\byou(r|rs|'ve|'re|'d)?\b/i)
        expect(preview).to include("Added 9 reviews to FPC for 8 inks.")
      end

      it "has the year as its page heading" do
        recap = published_recap.reload

        get "/y/#{recap.share_token}"

        expect(document.css("h1").map { _1.text.squish }).to eq(["2025 in ink"])
      end
    end

    it "is not indexed by search engines" do
      recap = published_recap.reload

      get "/y/#{recap.share_token}"

      expect(meta("robots")).to eq("noindex")
      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    end

    it "has link preview tags with the headline numbers and the year's static image" do
      recap = published_recap.reload

      get "/y/#{recap.share_token}"

      expect(meta("og:title")).to eq("2025 in ink on Fountain Pen Companion")
      expect(meta("og:description")).to eq(
        "2025 in ink on Fountain Pen Companion: 123 days with ink, 45 fills and 6 different inks."
      )
      expect(meta("og:url")).to eq("http://www.example.com/y/#{recap.share_token}")
      expect(meta("og:image")).to eq("http://www.example.com/images/year_in_review/community.png")
      expect(meta("twitter:card")).to eq("summary_large_image")
    end

    it "names the member only when they chose to" do
      hidden = published_recap.reload

      get "/y/#{hidden.share_token}"
      expect(response.body).not_to include("Ink Fan")
      expect(page_text).to include("Shared by a Fountain Pen Companion member")
      get "/y/#{hidden.share_token}.svg"
      expect(response.body).not_to include("Ink Fan")

      hidden.update!(share_options: { "pen" => true, "name" => true })
      get "/y/#{hidden.share_token}"
      expect(page_text).to include("Shared by Ink Fan")
      expect(meta("og:title")).to eq("2025 in ink, shared by Ink Fan")
      get "/y/#{hidden.share_token}.svg"
      expect(svg_text).to include("by Ink Fan")
    end

    it "shows Anonymous for a member without a name who chose to show it" do
      user.update!(name: nil)
      recap = published_recap(share_options: { "pen" => true, "name" => true }).reload

      get "/y/#{recap.share_token}"

      expect(page_text).to include("Shared by Anonymous")
    end

    it "shows the favourite pen only when the member keeps it on" do
      recap = published_recap.reload

      get "/y/#{recap.share_token}"
      expect(page_text).to include("Favourite pen: Lamy Safari")
      get "/y/#{recap.share_token}.svg"
      expect(svg_text).to include("Lamy Safari")

      recap.update!(share_options: { "pen" => false, "name" => false })
      get "/y/#{recap.share_token}"
      expect(response.body).not_to include("Lamy Safari")
      get "/y/#{recap.share_token}.svg", params: { size: "story" }
      expect(response.body).not_to include("Lamy Safari")
      get "/y/#{recap.share_token}.svg"
      expect(response.body).not_to include("Lamy Safari")
    end

    describe "not found" do
      it "for an unknown token" do
        published_recap

        get "/y/#{SecureRandom.base58(24)}"
        expect(response).to have_http_status(:not_found)
        get "/y/#{SecureRandom.base58(24)}.svg"
        expect(response).to have_http_status(:not_found)
      end

      it "for a recap that was never published" do
        recap_for

        get "/y/#{SecureRandom.base58(24)}"

        expect(response).to have_http_status(:not_found)
      end

      {
        "marked as spam" => {
          spam: true
        },
        "marked as a bot" => {
          bot: true
        },
        "waiting for their account to be deleted" => {
          deletion_requested_at: Time.current
        }
      }.each do |what, attributes|
        it "when the owner is #{what}" do
          recap = published_recap.reload
          user.update_columns(attributes)

          get "/y/#{recap.share_token}"
          expect(response).to have_http_status(:not_found)
          get "/y/#{recap.share_token}.svg"
          expect(response).to have_http_status(:not_found)
        end
      end

      it "before the year is released, except for admins" do
        recap = published_recap.reload
        cohort.update!(released_at: nil)

        get "/y/#{recap.share_token}"
        expect(response).to have_http_status(:not_found)
        get "/y/#{recap.share_token}.svg"
        expect(response).to have_http_status(:not_found)

        sign_in(user)
        get "/y/#{recap.share_token}"
        expect(response).to have_http_status(:not_found)

        sign_in(create(:user, :admin))
        get "/y/#{recap.share_token}"
        expect(response).to be_successful
        expect(page_text).to include("Not released yet")
      end
    end

    it "reads the recap and checks its inks with two queries, whatever the recap holds" do
      small = published_recap.reload
      other = create(:user)
      inks = create_list(:collected_ink, 3, user: other)
      big_sections = every_card_sections.deep_dup
      cards = big_sections.values.flatten.index_by { |card| card["type"] }
      cards["favourites"]["values"]["ink"]["collected_ink_id"] = inks[0].id
      cards["inks_in_community"]["values"]["most_shared"]["collected_ink_id"] = inks[1].id
      cards["inks_in_community"]["values"]["rarest"]["collected_ink_id"] = inks[2].id
      big =
        create(:year_in_review, user: other, cohort:, share_data: { "sections" => big_sections })
      YearInReview::UpdateShare.new(big, published: true).perform
      big.reload

      get "/y/#{small.share_token}"
      assert_queries_match(/SELECT/, count: 2) { get "/y/#{small.share_token}" }
      assert_queries_match(/SELECT/, count: 2) { get "/y/#{big.share_token}" }
      expect(page_text).to include("Shared Ink")
      assert_queries_match(/SELECT/, count: 2) { get "/y/#{big.share_token}.svg" }
    end
  end

  describe "share image" do
    it "is a landscape SVG with a short private cache" do
      recap = published_recap.reload

      get "/y/#{recap.share_token}.svg"

      expect(response).to be_successful
      expect(response.media_type).to eq("image/svg+xml")
      expect(response.headers["Cache-Control"]).to include("private")
      expect(response.headers["Cache-Control"]).to include("max-age=300")
      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
      expect(svg.root.name).to eq("svg")
      expect(%w[width height].map { svg.root[_1] }).to eq(%w[1200 630])
      expect(svg_text).to include("2025 in ink", "123", "days with ink", "Diamine Shared Blue")
      expect(svg_text).to include("Top 10% for fills", "fpc.ink")
      expect(response.body).not_to include("<script", "@font-face", "@import", "href=")
    end

    it "has a story size" do
      recap = published_recap.reload

      get "/y/#{recap.share_token}.svg", params: { size: "story" }

      expect(%w[width height].map { svg.root[_1] }).to eq(%w[1080 1920])
      expect(svg_text).to include("in ink", "Diamine Shared Blue")
    end

    it "falls back to the landscape size for sizes it does not know" do
      recap = published_recap.reload

      get "/y/#{recap.share_token}.svg", params: { size: "../../etc/passwd" }

      expect(%w[width height].map { svg.root[_1] }).to eq(%w[1200 630])
    end

    it "escapes what members typed, so the image stays well-formed XML" do
      user.update!(name: "Tom & <Jerry>")
      pen = recap_pen("<Lamy> & \"Safari\" 'x' \u0001")
      recap = recap_for(share_data: share_data(favourite_pen: pen))
      YearInReview::UpdateShare.new(recap, published: true, name: true).perform

      ["", "?size=story"].each do |query|
        get "/y/#{recap.reload.share_token}.svg#{query}"

        expect(response.body).to include("&lt;Lamy&gt; &amp;")
        expect(response.body).not_to include("<Lamy>", "<Jerry>")
        expect(svg_text).to include("<Lamy> & \"Safari\" 'x'", "by Tom & <Jerry>")
      end
    end
  end

  describe "stored images" do
    let!(:objects) { stub_spaces }

    def png_size
      require "vips"
      Vips::Image.new_from_buffer(response.body, "").size
    end

    it "sends the stored landscape PNG for download, never from a shared cache" do
      recap = store_images(published_recap.reload)

      get "/y/#{recap.share_token}.png"

      expect(response).to be_successful
      expect(response.media_type).to eq("image/png")
      expect(response.body.b).to eq(objects[recap.share_images["landscape"]["key"]].b)
      expect(png_size).to eq([1200, 630])
      expect(response.headers["Content-Disposition"]).to start_with("attachment")
      expect(response.headers["Content-Disposition"]).to include('filename="fpc-2025.png"')
      expect(response.headers["Cache-Control"]).to include("private", "no-store")
      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    end

    it "sends the story PNG for the story size, and the landscape one for sizes it does not know" do
      recap = store_images(published_recap.reload)

      get "/y/#{recap.share_token}.png", params: { size: "story" }
      expect(png_size).to eq([1080, 1920])
      expect(response.headers["Content-Disposition"]).to include('filename="fpc-2025-story.png"')

      get "/y/#{recap.share_token}.png", params: { size: "huge" }
      expect(png_size).to eq([1200, 630])
    end

    describe "not found" do
      it "while no image is stored yet" do
        recap = published_recap.reload

        get "/y/#{recap.share_token}.png"

        expect(response).to have_http_status(:not_found)
      end

      it "for images stored under an earlier link" do
        recap = store_images(published_recap.reload)
        old_token = recap.share_token
        recap.update_columns(share_token: "N3wTok3n")

        get "/y/N3wTok3n.png"
        expect(response).to have_http_status(:not_found)
        get "/y/#{old_token}.png"
        expect(response).to have_http_status(:not_found)
      end

      it "when the stored file is gone from the bucket" do
        recap = store_images(published_recap.reload)
        objects.clear

        get "/y/#{recap.share_token}.png"

        expect(response).to have_http_status(:not_found)
      end

      it "when the owner is marked as spam, before the images are deleted" do
        recap = store_images(published_recap.reload)
        user.update_columns(spam: true)

        get "/y/#{recap.share_token}.png"

        expect(response).to have_http_status(:not_found)
      end

      it "before the year is released, except for admins" do
        recap = store_images(published_recap.reload)
        cohort.update!(released_at: nil)

        get "/y/#{recap.share_token}.png"
        expect(response).to have_http_status(:not_found)

        sign_in(create(:user, :admin))
        get "/y/#{recap.share_token}.png"
        expect(response).to be_successful
      end
    end

    it "previews the share page with the stored landscape image once it is stored" do
      recap = published_recap.reload

      get "/y/#{recap.share_token}"
      expect(meta("og:image")).to eq("http://www.example.com/images/year_in_review/community.png")

      store_images(recap)
      get "/y/#{recap.share_token}"
      expect(meta("og:image")).to eq(
        "https://fpc.nyc3.cdn.digitaloceanspaces.com/#{recap.share_images["landscape"]["key"]}"
      )
      expect(meta("og:image")).to match(
        %r{/year-in-review/2025/share/#{recap.share_token}-landscape-\h{16}-\h{16}\.png\z}
      )
      expect(meta("og:image:width")).to eq("1200")
      expect(meta("og:image:height")).to eq("630")
    end

    it "never puts the member's Gravatar address or email hash into the share page" do
      gravatar = stub_gravatar
      user.update!(email: "ink.fan@example.com")
      recap = published_recap(share_options: { "pen" => true, "name" => true }).reload
      store_images(recap)

      get "/y/#{recap.share_token}"

      expect(gravatar).to have_been_requested.once
      expect(meta("og:image")).to start_with("https://fpc.nyc3.cdn.digitaloceanspaces.com/")
      expect(response.body).not_to include("gravatar", Digest::MD5.hexdigest("ink.fan@example.com"))
    end

    it "never puts the member's avatar into the SVG route, only into the stored PNGs" do
      gravatar = stub_gravatar
      recap = published_recap(share_options: { "pen" => true, "name" => true }).reload
      store_images(recap)

      [{}, { size: "story" }].each do |params|
        get("/y/#{recap.share_token}.svg", params:)

        expect(response).to be_successful
        expect(response.body).to include(user.name)
        expect(Nokogiri.XML(response.body).remove_namespaces!.css("image")).to be_empty
        expect(response.body).not_to include("data:image")
      end
      expect(gravatar).to have_been_requested.once
    end

    it "fetches no Gravatar while the member keeps their name off" do
      gravatar = stub_gravatar
      recap = published_recap.reload
      store_images(recap)

      expect(gravatar).not_to have_been_requested
    end

    it "replaces the images once an ink they show is made private, and deletes the old ones" do
      recap = published_recap.reload
      Sidekiq::Worker.drain_all
      old_keys = YearInReview.stored_share_image_keys(recap.reload.share_images)
      get "/y/#{recap.share_token}.png"
      old_png = response.body
      rendered = []
      allow(Vips::Image).to receive(:svgload_buffer).and_wrap_original do |original, svg|
        rendered << svg
        original.call(svg)
      end

      ink.update!(private: true)
      Sidekiq::Worker.drain_all

      expect(rendered.size).to eq(2)
      expect(rendered).to all(satisfy { |svg| !svg.include?("Shared Blue") })
      expect(objects.keys & old_keys).to be_empty
      expect(objects.keys).to match_array(
        YearInReview.stored_share_image_keys(recap.reload.share_images)
      )
      get "/y/#{recap.share_token}.png"
      expect(response.body).not_to eq(old_png)
    end

    it "deletes the images and clears their addresses when the member stops sharing" do
      recap = published_recap.reload
      Sidekiq::Worker.drain_all
      expect(objects.size).to eq(2)
      token = recap.share_token
      sign_in(user)

      delete "/year_in_review/2025/share"
      Sidekiq::Worker.drain_all

      expect(objects).to be_empty
      expect(recap.reload.share_images).to eq({})
      get "/y/#{token}"
      expect(response).to have_http_status(:not_found)
      get "/y/#{token}.png"
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "inks that are private or gone" do
    let(:cohort) do
      create(:year_in_review_cohort, :released, year: 2026, cutoff_on: Date.new(2026, 11, 13))
    end
    let(:user) { member(name: "Ink Fan") }

    def build_and_publish
      recap = YearInReview::Build.new(user:, cohort: cohort.reload).perform
      YearInReview::UpdateShare.new(recap, published: true).perform
      recap.reload
    end

    def bodies(recap)
      %w[html svg svg?size=story].to_h do |format|
        path = format == "html" ? "/y/#{recap.share_token}" : "/y/#{recap.share_token}.#{format}"
        get path
        expect(response).to be_successful
        Nokogiri.XML(response.body, &:strict) if format != "html"
        [format, response.body.downcase]
      end
    end

    def public_star
      cluster =
        create(:macro_cluster, brand_name: "Zzglowbrand", line_name: "", ink_name: "Glowworm")
      star =
        old_ink(
          user,
          brand_name: "Zzglowbrand",
          ink_name: "Glowworm",
          color: "#a1b2c3",
          micro_cluster: create(:micro_cluster, macro_cluster: cluster)
        )
      2.times { |n| old_ink(user, brand_name: "Zzglowbrand", ink_name: "Plain #{n}", color: "") }
      pen = old_pen(user, brand: "Lamy", model: "Safari")
      fills = Array.new(3) { fill(user, ink: star, pen:, on: Date.new(2026, 3, 1)) }
      10.times { |day| use(fills.first, on: Date.new(2026, 4, 1) + day) }
      star
    end

    it "shows a public ink while it is public" do
      public_star
      recap = build_and_publish

      found = bodies(recap)

      expect(found["html"]).to include("glowworm", "zzglowbrand", "a1b2c3")
      expect(found["svg"]).to include("glowworm", "a1b2c3")
      expect(found["svg?size=story"]).to include("glowworm", "a1b2c3")
    end

    {
      "made private" => ->(ink) { ink.update!(private: true) },
      "deleted" => ->(ink) { ink.destroy! }
    }.each do |what, change|
      it "drops its name, brand and colour from the share page and images once it is #{what}" do
        star = public_star
        recap = build_and_publish
        change.call(star.reload)

        bodies(recap).each do |format, body|
          %w[glowworm zzglowbrand a1b2c3].each do |secret|
            expect(body).not_to include(secret), "#{format} still shows #{secret}"
          end
        end
        get "/y/#{recap.share_token}"
        expect(meta("og:description")).to include("3 fills")
      end
    end

    describe "the top brand" do
      def brand_inks
        oldest =
          add_ink(user, at: Time.utc(2018, 1, 1), brand_name: "Otherbrand", ink_name: "Oldest")
        fill(user, ink: oldest, on: Date.new(2026, 3, 1))
        Array.new(4) { |n| old_ink(user, brand_name: "Zqbrand", ink_name: "Plain #{n}") }
      end

      it "names the brand and its counts while every ink of the brand is public" do
        brand_inks
        recap = build_and_publish

        expect(bodies(recap)["html"]).to include("zqbrand")
        get "/y/#{recap.share_token}"
        expect(page_text).to include("4 of 5 inks")
      end

      it "drops the brand from the share page and images once one of its inks is private" do
        inks = brand_inks
        recap = build_and_publish
        inks.last.update!(private: true)

        bodies(recap).each do |format, body|
          expect(body).not_to include("zqbrand"), "#{format} still names the brand"
        end
        get "/y/#{recap.share_token}"
        expect(page_text).not_to include("4 of 5 inks")
      end
    end

    it "never shows an ink that was private when the recap was built" do
      cluster =
        create(:macro_cluster, brand_name: "Zzsecretbrand", line_name: "", ink_name: "Hushhush")
      secret =
        old_ink(
          user,
          brand_name: "Zzsecretbrand",
          ink_name: "Hushhush",
          color: "#abcdef",
          private: true,
          micro_cluster: create(:micro_cluster, macro_cluster: cluster)
        )
      2.times do |n|
        old_ink(user, brand_name: "Zzsecretbrand", ink_name: "Shh #{n}", private: true)
      end
      fills = Array.new(3) { fill(user, ink: secret, on: Date.new(2026, 3, 1)) }
      10.times { |day| use(fills.first, on: Date.new(2026, 4, 1) + day) }
      recap = build_and_publish

      bodies(recap).each do |format, body|
        %w[hushhush zzsecretbrand abcdef].each do |text|
          expect(body).not_to include(text), "#{format} shows #{text}"
        end
      end
      get "/y/#{recap.share_token}"
      expect(meta("og:description")).to eq(
        "2026 in ink on Fountain Pen Companion: 11 days with ink, 3 fills and 1 different ink."
      )
    end
  end

  describe "ranking opt-out" do
    def rankings_shown
      get "/year_in_review/2025"
      private_page = document
      get "/y/#{@token}"
      share_page = document
      get "/y/#{@token}.svg"
      landscape = svg_text
      get "/y/#{@token}.svg", params: { size: "story" }
      story = svg_text
      {
        private_page: private_page.css("[data-section='rankings'] [data-card='ranking']").size,
        preview: private_page.css("[data-share='preview'] [data-card='ranking']").size,
        share_page: share_page.css("[data-card='ranking']").size,
        landscape: landscape.include?("Top 10% for fills"),
        story: story.include?("Top 10% for fills")
      }
    end

    it "hides the rankings everywhere once the member turns them off on the account page" do
      recap =
        published_recap(
          data:
            recap_data(
              sections: {
                "rankings" => [recap_card("ranking", "metric" => "fills", "bucket" => 10)]
              }
            )
        ).reload
      @token = recap.share_token
      sign_in(user)
      expect(rankings_shown).to eq(
        private_page: 1,
        preview: 1,
        share_page: 1,
        landscape: true,
        story: true
      )

      put "/account", params: { user: { preferences: { year_in_review_rankings: "0" } } }

      expect(response).to redirect_to("/account")
      expect(user.reload.preferences).to eq("year_in_review_rankings" => false)
      expect(rankings_shown).to eq(
        private_page: 0,
        preview: 0,
        share_page: 0,
        landscape: false,
        story: false
      )
      get "/y/#{@token}"
      expect(page_text).to include("Diamine Shared Blue")
      expect(page_text).not_to include("Top 10%")
      get "/y/#{@token}.svg"
      expect(svg_text).to include("123", "days with ink", "Diamine Shared Blue")

      put "/account", params: { user: { preferences: { year_in_review_rankings: "1" } } }

      expect(user.reload.preferences).to eq("year_in_review_rankings" => true)
      expect(rankings_shown).to eq(
        private_page: 1,
        preview: 1,
        share_page: 1,
        landscape: true,
        story: true
      )
    end

    it "keeps the opted out member's recap and the cohort's rankings as they were" do
      recap = published_recap.reload
      sign_in(user)

      expect do
        put "/account", params: { user: { preferences: { year_in_review_rankings: "0" } } }
      end.not_to(change { [recap.reload.attributes, cohort.reload.attributes] })
    end
  end
end
