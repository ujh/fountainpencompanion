require "rails_helper"
require "active_record/testing/query_assertions"

describe YearInReview::ShareCard do
  include RSpec::Rails::MinitestAssertionAdapter
  include ActiveRecord::Assertions::QueryAssertions
  include YearInReviewRecapData

  let(:user) { create(:user, name: "Ink Fan") }
  let(:inks) do
    %w[
      favourite
      pairing
      swatch
      brand
      other_brand
      last_brand
      shared
      rare
      oldest
      milestone
      first
    ].index_with { |name| create(:collected_ink, user:, ink_name: name.capitalize) }
  end

  def ref(name, **attributes)
    recap_ink("#{name.capitalize} Ink", collected_ink_id: inks.fetch(name).id, **attributes)
  end

  def share_sections
    {
      "your_year" => [
        recap_card("intro", "member_since" => 2017, "member_year" => 9, "new_member" => false),
        recap_card("favourites", "ink" => ref("favourite", fills: 7)),
        recap_card(
          "writing_days",
          "days" => 40,
          "top_pairing" => {
            "ink" => ref("pairing"),
            "days" => 12
          }
        )
      ],
      "collection" => [
        recap_card(
          "palette",
          "swatches" => [
            { "hex" => "#f25957", "collected_ink_id" => inks["swatch"].id },
            { "hex" => "#2b672c", "collected_ink_id" => inks["favourite"].id }
          ],
          "families" => [{ "family" => "red", "share" => 0.5 }],
          "coloured_inks" => 2
        ),
        recap_card(
          "top_brand",
          "brand" => "Brand Co",
          "inks" => 3,
          "total_inks" => 9,
          "collected_ink_id" => inks["brand"].id,
          "collected_ink_ids" => inks.values_at("brand", "other_brand", "last_brand").map(&:id)
        ),
        recap_card(
          "inks_in_community",
          "most_shared" => ref("shared", owners: 900),
          "rarest" => ref("rare", owners: 1)
        ),
        recap_card("still_with_you", "item" => "ink", "since" => "2017-06-03", **ref("oldest")),
        recap_card("milestone", "count" => 100, "ink" => ref("milestone"))
      ],
      "contributions" => [
        recap_card("first_on_fpc", "inks" => 2, "examples" => [ref("first", members_since: 4)])
      ],
      "rankings" => [recap_card("ranking", "metric" => "fills", "bucket" => 10)]
    }
  end

  def recap_with(sections: share_sections, favourite_pen: recap_pen("Lamy Safari"), **attributes)
    share_data = { "schema_version" => 1, "year" => 2025, "sections" => sections }
    share_data["favourite_pen"] = favourite_pen if favourite_pen
    create(:year_in_review, user:, share_data:, **attributes)
  end

  def card(share, type)
    share.card(type)
  end

  def types(share)
    share
      .sections
      .values_at(*YearInReviewsHelper::YEAR_IN_REVIEW_SECTIONS.keys)
      .compact
      .flatten
      .map { |entry| entry["type"] }
  end

  it "keeps every card and value while all inks are public" do
    share = described_class.new(recap_with)

    expect(share.sections).to eq(share_sections)
    expect(share.data).to eq("year" => share.year, "sections" => share_sections)
  end

  describe "inks that are no longer public" do
    def redacted(change)
      recap = recap_with
      change.call(inks)
      described_class.new(recap.reload)
    end

    {
      "made private" => ->(ink) { ink.update!(private: true) },
      "deleted" => ->(ink) { ink.destroy! }
    }.each do |what, change|
      context "when every ink was #{what}" do
        let(:share) { redacted(->(all) { all.each_value { |ink| change.call(ink) } }) }

        it "drops each named or coloured field, and the cards left without content" do
          expect(types(share)).to eq(%w[intro writing_days palette milestone first_on_fpc ranking])
          expect(card(share, "writing_days")).to eq("days" => 40)
          expect(card(share, "palette")).to eq(
            "families" => [{ "family" => "red", "share" => 0.5 }],
            "coloured_inks" => 2
          )
          expect(card(share, "milestone")).to eq("count" => 100)
          expect(card(share, "first_on_fpc")).to eq("inks" => 2)
          share_json = share.data.to_json
          expect(share_json).not_to include("collected_ink_id", "Brand Co", "#f25957", "#123456")
        end
      end
    end

    it "drops only the fields of the inks that were made private" do
      share =
        redacted(
          lambda do |all|
            all.values_at("swatch", "rare", "first", "favourite").each { _1.update!(private: true) }
          end
        )

      expect(types(share)).to eq(
        %w[
          intro
          writing_days
          palette
          top_brand
          inks_in_community
          still_with_you
          milestone
          first_on_fpc
          ranking
        ]
      )
      expect(card(share, "palette")).not_to have_key("swatches")
      expect(card(share, "inks_in_community").keys).to eq(["most_shared"])
      expect(card(share, "first_on_fpc")).to eq("inks" => 2)
      expect(card(share, "writing_days")["top_pairing"]["ink"]["name"]).to eq("Pairing Ink")
    end

    it "keeps the swatches of public inks and drops the others" do
      share = redacted(->(all) { all["swatch"].update!(private: true) })

      expect(card(share, "palette")["swatches"]).to eq(
        [{ "hex" => "#2b672c", "collected_ink_id" => inks["favourite"].id }]
      )
    end

    describe "top brand" do
      it "keeps the card while every ink of the brand is public" do
        share = redacted(->(all) { all["favourite"].update!(private: true) })

        expect(card(share, "top_brand")).to include("brand" => "Brand Co", "inks" => 3)
      end

      {
        "made private" => ->(ink) { ink.update!(private: true) },
        "deleted" => ->(ink) { ink.destroy! },
        "moved to another member" => ->(ink) do
          ink.update_columns(user_id: FactoryBot.create(:user).id)
        end
      }.each do |what, change|
        it "drops the card when one ink of the brand was #{what}" do
          share = redacted(->(all) { change.call(all["last_brand"]) })

          expect(types(share)).not_to include("top_brand")
          expect(share.data.to_json).not_to include("Brand Co")
        end
      end

      it "drops the card when the brand's ink ids are not a list" do
        sections = {
          "collection" => [
            recap_card(
              "top_brand",
              "brand" => "Brand Co",
              "collected_ink_id" => inks["brand"].id,
              "collected_ink_ids" => "everything"
            )
          ]
        }

        expect(types(described_class.new(recap_with(sections:)))).to be_empty
      end

      describe "in a recap generated before the brand's ink ids were stored" do
        let(:sections) do
          {
            "collection" => [
              recap_card(
                "top_brand",
                "brand" => "Brand Co",
                "inks" => 3,
                "collected_ink_id" => inks["brand"].id
              )
            ]
          }
        end

        it "keeps the card while the representative ink is public" do
          recap = recap_with(sections:)
          inks["last_brand"].update!(private: true)

          expect(card(described_class.new(recap), "top_brand")).to include("brand" => "Brand Co")
        end

        it "drops the card once the representative ink is private" do
          recap = recap_with(sections:)
          inks["brand"].update!(private: true)

          expect(types(described_class.new(recap))).to be_empty
        end
      end
    end

    it "drops inks of other members" do
      recap = recap_with
      inks["rare"].update_columns(user_id: create(:user).id)

      expect(card(described_class.new(recap), "inks_in_community").keys).to eq(["most_shared"])
    end

    it "drops references without an ink id" do
      sections = {
        "your_year" => [
          recap_card("favourites", "ink" => { "name" => "Mystery", "hex" => "#123456" })
        ]
      }

      expect(described_class.new(recap_with(sections:)).sections).to eq("your_year" => [])
    end

    it "looks up every ink with one query" do
      share = described_class.new(recap_with)

      assert_queries_match(/collected_inks/, count: 1) { share.sections }
      assert_queries_match(/collected_inks/, count: 0) { share.data }
    end

    it "does not query without inks" do
      sections = { "your_year" => [recap_card("fills", "fills" => 3)] }
      share = described_class.new(recap_with(sections:))

      assert_queries_match(/collected_inks/, count: 0) { share.sections }
    end
  end

  describe "pens" do
    it "shows the favourite pen by default" do
      expect(described_class.new(recap_with).favourite_pen).to include("name" => "Lamy Safari")
    end

    it "hides the favourite pen when the member turned it off" do
      share = described_class.new(recap_with(share_options: { "pen" => false, "name" => false }))

      expect(share.show_pen?).to be(false)
      expect(share.favourite_pen).to be_nil
    end

    it "has no favourite pen when the member has none" do
      expect(described_class.new(recap_with(favourite_pen: nil)).favourite_pen).to be_nil
    end

    it "names pens nowhere else, even if the stored cards held one" do
      sections = {
        "your_year" => [
          recap_card(
            "favourites",
            "ink" => ref("favourite"),
            "pen" => recap_pen("Busiest Pen", fills: 3)
          ),
          recap_card(
            "writing_days",
            "days" => 40,
            "top_pairing" => {
              "ink" => ref("pairing"),
              "pen" => recap_pen("Pairing Pen"),
              "days" => 12
            }
          )
        ],
        "collection" => [
          recap_card(
            "still_with_you",
            "item" => "pen",
            "since" => "2017-06-03",
            "name" => "Old Pen"
          ),
          recap_card("pens_in_community", "most_shared" => { "name" => "Model Pen", "owners" => 3 })
        ]
      }

      share = described_class.new(recap_with(sections:))

      expect(share.data.to_json).not_to include(
        "Busiest Pen",
        "Pairing Pen",
        "Old Pen",
        "Model Pen"
      )
      expect(types(share)).to eq(%w[favourites writing_days])
    end
  end

  describe "name" do
    it "hides the name by default" do
      share = described_class.new(recap_with)

      expect(share.show_name?).to be(false)
      expect(share.name).to be_nil
    end

    it "shows the public name when the member turned it on" do
      share = described_class.new(recap_with(share_options: { "pen" => true, "name" => true }))

      expect(share.name).to eq("Ink Fan")
    end

    it "shows Anonymous for members without a name" do
      user.update!(name: "")
      share = described_class.new(recap_with(share_options: { "pen" => true, "name" => true }))

      expect(share.name).to eq("Anonymous")
    end
  end

  describe "rankings" do
    it "shows the ranking badges by default" do
      share = described_class.new(recap_with)

      expect(share.cards("ranking")).to eq([{ "metric" => "fills", "bucket" => 10 }])
    end

    it "leaves out the rankings of a member who hid them, and nothing else" do
      user.update!(preferences: { "year_in_review_rankings" => false })
      share = described_class.new(recap_with)

      expect(share.sections).to eq(share_sections.except("rankings"))
      expect(share.cards("ranking")).to eq([])
    end
  end

  it "reads nothing from the private data" do
    recap =
      recap_with(
        data: recap_data(sections: { "your_year" => [recap_card("suggester", "runs" => 9)] })
      )

    expect(types(described_class.new(recap))).not_to include("suggester")
  end
end
