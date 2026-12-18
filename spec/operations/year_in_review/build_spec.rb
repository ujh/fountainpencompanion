require "rails_helper"
require "active_record/testing/query_assertions"

describe YearInReview::Build do
  include RSpec::Rails::MinitestAssertionAdapter
  include ActiveSupport::Testing::Assertions
  include ActiveRecord::Assertions::QueryAssertions
  include YearInReviewHelpers

  let(:community) do
    {
      "numbers" => {
        "new_members" => {
          "count" => 1560,
          "members" => 1560
        }
      },
      "built_by_the_community" => {
        "contributors" => {
          "count" => 274,
          "members" => 274
        }
      }
    }
  end
  let(:cohort) do
    create(
      :year_in_review_cohort,
      year: 2026,
      cutoff_on: Date.new(2026, 11, 13),
      community:,
      distributions: {
      }
    )
  end
  let(:user) { member }

  def recap_for(member = user)
    described_class.new(user: member, cohort: cohort.reload).perform&.reload
  end

  def cards(recap, section = nil, data: recap.data)
    sections = data["sections"]
    section ? sections.fetch(section) : sections.values.flatten
  end

  def card(recap, type, data: recap.data)
    cards(recap, data:).find { |entry| entry["type"] == type }&.fetch("values")
  end

  def types(recap, section = nil, data: recap.data)
    cards(recap, section, data:).map { |entry| entry["type"] }
  end

  def clustered_ink(user, cluster, at: Time.utc(2019, 1, 1), ignored: false, **attributes)
    micro_cluster = create(:micro_cluster, macro_cluster: cluster, ignored:)
    add_ink(user, at:, micro_cluster:, **attributes)
  end

  def fills_of(user, count, ink: old_ink(user), pen: old_pen(user), on: Date.new(2026, 3, 1))
    Array.new(count) { fill(user, ink:, pen:, on:) }
  end

  def use_on_days(currently_inked, days, from: Date.new(2026, 4, 1))
    days.times { |day| use(currently_inked, on: from + day) }
  end

  def pen_of_model(user, model, **attributes)
    variant =
      create(:pens_model_variant, model_micro_cluster: create(:pens_model_micro_cluster, model:))
    old_pen(
      user,
      pens_micro_cluster: create(:pens_micro_cluster, model_variant: variant),
      **attributes
    )
  end

  describe "saving" do
    it "builds nothing for a member without activity in the year" do
      old_ink(user)

      expect(recap_for).to be_nil
      expect(YearInReview.count).to eq(0)
    end

    it "saves the recap of the cohort's year with string keys" do
      add_ink(user)

      recap = travel_to(Time.utc(2027, 1, 6, 12)) { recap_for }

      expect(recap).to have_attributes(
        user:,
        cohort:,
        year: 2026,
        profile: "P5",
        generated_at: Time.utc(2027, 1, 6, 12)
      )
      expect(recap.data).to include(
        "schema_version" => 1,
        "year" => 2026,
        "member_since" => "2020-01-01",
        "new_member" => false,
        "activity_profile" => "P5"
      )
      expect(recap.data["sections"].keys).to match_array(
        %w[your_year collection contributions rankings]
      )
      expect(recap.share_data).to include("schema_version" => 1, "year" => 2026)
    end

    it "updates the member's recap on a second run and keeps the share settings" do
      add_ink(user)
      first = recap_for
      first.update!(
        share_token: "token",
        published_at: Time.utc(2027, 1, 7),
        share_options: {
          "pen" => false,
          "name" => true
        }
      )
      add_pen(user)

      second = travel_to(Time.utc(2027, 1, 8)) { recap_for }

      expect(second.id).to eq(first.id)
      expect(second).to have_attributes(
        share_token: "token",
        published_at: Time.utc(2027, 1, 7),
        share_options: {
          "pen" => false,
          "name" => true
        },
        generated_at: Time.utc(2027, 1, 8)
      )
      expect(card(second, "added")).to eq(
        "inks" => 1,
        "inks_by_kind" => {
          "bottle" => 1
        },
        "pens" => 1
      )
      expect(YearInReview.count).to eq(1)
    end

    it "keeps the recap a duplicate job saved while this one was building" do
      add_ink(user)
      allow(YearInReview::Tips).to receive(:new).and_wrap_original do |original, **arguments|
        create(:year_in_review, user:, cohort:, share_token: "token", profile: "P7")
        original.call(**arguments)
      end

      recap = recap_for

      expect(YearInReview.where(user:).count).to eq(1)
      expect(recap).to have_attributes(share_token: "token", profile: "P5")
    end

    it "saves in one statement, so duplicate jobs cannot both insert the member's recap" do
      add_ink(user)
      build = described_class.new(user:, cohort:)

      assert_queries_match(/INSERT INTO "year_in_reviews"/, count: 1) do
        assert_queries_match(/ON CONFLICT \("user_id","year"\) DO UPDATE/, count: 1) do
          build.perform
        end
      end
      assert_queries_match(/INSERT INTO "year_in_reviews"/, count: 1) { build.perform }
      expect(YearInReview.count).to eq(1)
    end

    it "returns the attributes without saving them" do
      add_ink(user)

      attributes = described_class.new(user:, cohort:).attributes

      expect(attributes).to include(year: 2026, cohort:, profile: "P5")
      expect(attributes[:data]["sections"]["collection"].first["type"]).to eq("collection")
      expect(YearInReview.count).to eq(0)
    end

    it "previews an unsaved recap of the member" do
      add_ink(user)

      preview = described_class.new(user:, cohort:).preview

      expect(preview).to be_new_record
      expect(preview).to have_attributes(user:, cohort:, year: 2026, profile: "P5")
      expect(preview.data["sections"]["collection"].first["type"]).to eq("collection")
      expect(YearInReview.count).to eq(0)
    end

    it "previews nothing for a member without activity in the year" do
      old_ink(user)

      expect(described_class.new(user:, cohort:).preview).to be_nil
    end

    it "counts what happened up to the cohort's cutoff" do
      add_ink(user, at: Time.utc(2026, 11, 12))
      add_ink(user, at: Time.utc(2026, 11, 13))
      fill(user, on: Date.new(2026, 11, 13))

      recap = recap_for

      expect(card(recap, "added")).to eq("inks" => 1, "inks_by_kind" => { "bottle" => 1 })
      expect(card(recap, "fills")).to be_nil
    end
  end

  describe "your year" do
    it "introduces an existing member with the year of membership" do
      add_ink(user)

      expect(card(recap_for, "intro")).to eq(
        "member_since" => 2020,
        "member_year" => 7,
        "new_member" => false
      )
    end

    it "welcomes a new member with the month they joined and the number of new members" do
      newcomer = member(created_at: Time.utc(2026, 8, 3))
      add_ink(newcomer, at: Time.utc(2026, 8, 3))

      expect(card(recap_for(newcomer), "intro")).to eq(
        "member_since" => 2026,
        "member_year" => 1,
        "new_member" => true,
        "joined_month" => 8,
        "new_members" => 1560
      )
    end

    it "shows the days with ink and their months" do
      add_ink(user, at: Time.utc(2026, 1, 5))
      fill(user, on: Date.new(2026, 3, 1))

      expect(card(recap_for, "days_with_ink")).to eq(
        "days" => 2,
        "by_month" => [1, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0]
      )
    end

    it "counts fills, refills, pairs, inks and pens, and has no fills card without fills" do
      ink = old_ink(user)
      pen = old_pen(user)
      fills_of(user, 2, ink:, pen:)
      fill(user, pen:, on: Date.new(2026, 3, 2))

      expect(card(recap_for, "fills")).to eq(
        "fills" => 3,
        "refills" => 1,
        "unique_pairs" => 2,
        "inks" => 2,
        "pens" => 1
      )

      other = member
      add_ink(other)
      expect(types(recap_for(other))).not_to include("fills")
    end

    describe "favourites" do
      it "picks the ink filled most often, adding up the inks of one cluster, and the busiest pen" do
        cluster = create(:macro_cluster, brand_name: "Sailor", line_name: "", ink_name: "Yama-Budo")
        pen = old_pen(user, brand: "Pilot", model: "Custom 74")
        fills_of(user, 2, ink: clustered_ink(user, cluster, ink_name: "Yama Budo"), pen:)
        fills_of(user, 1, ink: clustered_ink(user, cluster, kind: "sample"), pen:)
        fills_of(user, 2, ink: old_ink(user, brand_name: "Diamine", ink_name: "Oxblood"))
        favourite = user.collected_inks.find_by(ink_name: "Yama Budo")

        expect(card(recap_for, "favourites")).to eq(
          "ink" => {
            "name" => "Sailor Yama-Budo",
            "collected_ink_id" => favourite.id,
            "macro_cluster_id" => cluster.id,
            "hex" => "#40e0d0",
            "fills" => 3
          },
          "pen" => {
            "name" => "Pilot Custom 74",
            "collected_pen_id" => pen.id,
            "fills" => 3
          }
        )
      end

      it "has no card below three fills and leaves out an ink filled only once" do
        pen = old_pen(user)
        2.times { fill(user, pen:, on: Date.new(2026, 3, 1)) }

        expect(types(recap_for)).not_to include("favourites")

        fill(user, pen:, on: Date.new(2026, 3, 1))

        expect(card(recap_for, "favourites").keys).to eq(["pen"])
      end
    end

    describe "writing days" do
      it "shows usage days, the longest streak and the top pairing from ten usage days" do
        ink = old_ink(user, brand_name: "Diamine", ink_name: "Oxblood")
        pen = old_pen(user, brand: "Lamy", model: "Safari")
        filled = fill(user, ink:, pen:, on: Date.new(2026, 3, 1))
        use_on_days(filled, 9)

        expect(types(recap_for)).not_to include("writing_days")

        use(filled, on: Date.new(2026, 6, 1))

        expect(card(recap_for, "writing_days")).to eq(
          "days" => 10,
          "longest_streak" => 9,
          "records" => 10,
          "top_pairing" => {
            "ink" => {
              "name" => "Diamine Oxblood",
              "collected_ink_id" => ink.id,
              "hex" => "#40e0d0"
            },
            "pen" => {
              "name" => "Lamy Safari",
              "collected_pen_id" => pen.id
            },
            "days" => 10
          }
        )
      end
    end

    describe "finished and retired" do
      it "counts finished samples, retired inks, rehomed pens and cleaned pens without refills" do
        old_ink(user, kind: "sample", archived_on: Date.new(2026, 2, 1))
        old_ink(user, kind: "bottle", archived_on: Date.new(2026, 2, 1))
        old_ink(user, kind: "cartridge", archived_on: Date.new(2026, 2, 1))
        old_pen(user, archived_on: Date.new(2026, 2, 1))
        ink = old_ink(user)
        pen = old_pen(user)
        fill(user, ink:, pen:, on: Date.new(2026, 3, 1), archived_on: Date.new(2026, 4, 1))
        fill(user, ink:, pen:, on: Date.new(2026, 4, 1), archived_on: Date.new(2026, 5, 2))

        expect(card(recap_for, "finished_and_retired")).to eq(
          "samples_finished" => 1,
          "bottles_retired" => 1,
          "other_inks_retired" => 1,
          "pens_rehomed" => 1,
          "pens_cleaned" => 1
        )
      end

      it "has no card when nothing was archived or cleaned and leaves out zeros" do
        add_ink(user)
        expect(types(recap_for)).not_to include("finished_and_retired")

        old_pen(user, archived_on: Date.new(2026, 2, 1))
        expect(card(recap_for, "finished_and_retired")).to eq("pens_rehomed" => 1)
      end
    end

    it "counts suggester runs and has no card without any" do
      add_ink(user)
      expect(types(recap_for)).not_to include("suggester")

      run_suggester(user)
      expect(card(recap_for, "suggester")).to eq("runs" => 1)
    end
  end

  describe "collection" do
    it "counts the inks by kind and the pens still in the collection at the cutoff" do
      add_ink(user, kind: "bottle")
      old_ink(user, kind: "sample")
      old_ink(user, kind: nil)
      old_ink(user, kind: "bottle", archived_on: Date.new(2026, 11, 12))
      old_ink(user, kind: "bottle", archived_on: Date.new(2026, 11, 13))
      add_ink(user, kind: "bottle", at: Time.utc(2026, 11, 13))
      old_pen(user)
      old_pen(user, archived_on: Date.new(2026, 5, 1))

      expect(card(recap_for, "collection")).to eq(
        "inks" => 4,
        "inks_by_kind" => {
          "bottle" => 2,
          "sample" => 1,
          "other" => 1
        },
        "pens" => 1
      )
    end

    it "has no collection card when nothing is left in the collection at the cutoff" do
      add_ink(user, archived_on: Date.new(2026, 9, 1))

      recap = recap_for

      expect(types(recap, "collection")).not_to include("collection")
      expect(card(recap, "added")).to eq("inks" => 1, "inks_by_kind" => { "bottle" => 1 })
    end

    it "shows what an existing member added, worded as added" do
      add_ink(user, kind: "sample")
      add_pen(user)

      recap = recap_for

      expect(types(recap, "collection")).to start_with("collection", "added")
      expect(card(recap, "added")).to eq(
        "inks" => 1,
        "inks_by_kind" => {
          "sample" => 1
        },
        "pens" => 1
      )
    end

    it "has no added card when an existing member added nothing" do
      fill(user, on: Date.new(2026, 3, 1))

      recap = recap_for

      expect(card(recap, "collection")).to eq(
        "inks" => 1,
        "inks_by_kind" => {
          "bottle" => 1
        },
        "pens" => 1
      )
      expect(types(recap, "collection")).not_to include("added")
    end

    it "has no catalogued so far card when a new member added nothing" do
      newcomer = member(created_at: Time.utc(2026, 1, 1))
      fill(newcomer, on: Date.new(2026, 3, 1))

      recap = recap_for(newcomer)

      expect(card(recap, "fills")).to include("fills" => 1)
      expect(types(recap, "collection")).not_to include("catalogued_so_far", "collection", "added")
    end

    it "merges the collection and the additions of a new member into one card" do
      newcomer = member(created_at: Time.utc(2026, 2, 1))
      add_ink(newcomer, kind: "bottle")
      add_ink(newcomer, kind: "bottle", archived_on: Date.new(2026, 9, 1))

      recap = recap_for(newcomer)

      expect(types(recap, "collection")).not_to include("collection", "added")
      expect(card(recap, "catalogued_so_far")).to eq(
        "inks" => 2,
        "inks_by_kind" => {
          "bottle" => 2
        }
      )
    end

    describe "palette" do
      it "shows real swatches sorted by colour, the top three families and the family count" do
        %w[#0000ff #ff0000 #00aa00 #3355ff #ffff00].each { |hex| old_ink(user, color: hex) }
        old_ink(user, color: "#0000ff")
        old_ink(user, color: "")
        add_ink(user, color: "#ff0000", archived_on: Date.new(2026, 2, 1))

        palette = card(recap_for, "palette")

        expect(palette["swatches"].map { |swatch| swatch["hex"] }).to eq(
          %w[#ff0000 #ffff00 #00aa00 #3355ff #0000ff]
        )
        expect(palette["families"]).to eq(
          [
            { "family" => "blue", "share" => 0.5 },
            { "family" => "red", "share" => 0.1667 },
            { "family" => "yellow", "share" => 0.1667 }
          ]
        )
        expect(palette).to include("family_count" => 4, "coloured_inks" => 6)
      end

      it "keeps one swatch per colour and samples evenly across the colours above the limit" do
        stub_const("YearInReview::Cards::SWATCHES", 2)
        add_pen(user)
        %w[#ff0000 #ff0000 #ffff00 #00aa00 #0000ff].each { |hex| old_ink(user, color: hex) }

        palette = card(recap_for, "palette")

        expect(palette["swatches"].map { |swatch| swatch["hex"] }).to eq(%w[#ff0000 #00aa00])
        expect(palette).to include("coloured_inks" => 5, "family_count" => 4)
      end

      it "has no palette without a coloured ink" do
        add_ink(user, color: "")

        expect(types(recap_for)).not_to include("palette")
      end
    end

    describe "top brand" do
      it "names the brand with the most inks from three inks on, by brand cluster" do
        brand = create(:brand_cluster, name: "Diamine")
        3.times do
          cluster = create(:macro_cluster, brand_cluster: brand)
          clustered_ink(user, cluster, brand_name: "diamine")
        end
        2.times { old_ink(user, brand_name: "Sailor") }
        add_ink(user, brand_name: "Pilot")

        top_brand = card(recap_for, "top_brand")

        expect(top_brand).to include(
          "brand" => "Diamine",
          "inks" => 3,
          "total_inks" => 6,
          "brands" => 3
        )
      end

      it "has no card when no brand has three inks" do
        2.times { add_ink(user, brand_name: "Diamine") }

        expect(types(recap_for)).not_to include("top_brand")
      end
    end

    describe "inks in the community" do
      it "shows the rarest and the most shared public clustered ink with their owners" do
        popular = create(:macro_cluster, brand_name: "Sailor", line_name: "", ink_name: "Yama-Budo")
        rare = create(:macro_cluster, brand_name: "Rare", line_name: "", ink_name: "One")
        secret = create(:macro_cluster, brand_name: "Secret", line_name: "", ink_name: "Few")
        mine = clustered_ink(user, popular)
        rare_ink = clustered_ink(user, rare)
        clustered_ink(user, secret, private: true)
        add_ink(user)
        2.times { clustered_ink(member, popular) }
        clustered_ink(member, popular, private: true)
        clustered_ink(member(spam: true), popular)
        clustered_ink(member, rare, at: Time.utc(2026, 11, 13))

        expect(card(recap_for, "inks_in_community")).to eq(
          "most_shared" => {
            "name" => "Sailor Yama-Budo",
            "collected_ink_id" => mine.id,
            "macro_cluster_id" => popular.id,
            "hex" => "#40e0d0",
            "owners" => 3
          },
          "rarest" => {
            "name" => "Rare One",
            "collected_ink_id" => rare_ink.id,
            "macro_cluster_id" => rare.id,
            "hex" => "#40e0d0",
            "owners" => 1
          }
        )
      end

      it "has no card with only private or unclustered inks" do
        clustered_ink(user, create(:macro_cluster), private: true)
        clustered_ink(user, create(:macro_cluster), ignored: true)
        add_ink(user)

        expect(types(recap_for)).not_to include("inks_in_community")
      end
    end

    describe "pens" do
      it "counts the pens, their brands and the nib mix" do
        old_ink(user)
        old_pen(user, brand: "Lamy", nib: "EF")
        old_pen(user, brand: "lamy ", nib: "F")
        old_pen(user, brand: "Pilot", model: "Custom 74", nib: "M")
        old_pen(user, brand: "Pilot", nib: "1.1 stub")
        old_pen(user, brand: "TWSBI", nib: "")
        add_pen(user, brand: "Pelikan", nib: "B", archived_on: Date.new(2026, 7, 1))

        recap = recap_for

        expect(card(recap, "pens")).to eq(
          "pens" => 5,
          "brands" => 3,
          "nib_mix" => {
            "extra_fine" => 1,
            "fine" => 1,
            "medium" => 1,
            "special" => 1
          }
        )
        expect(types(recap)).not_to include("nib_mix")
      end

      it "gives the nib mix its own card when the member has only pens" do
        add_pen(user, nib: "B")
        add_pen(user, nib: "")

        recap = recap_for

        expect(card(recap, "pens")).to eq("pens" => 2, "brands" => 1)
        expect(card(recap, "nib_mix")).to eq("nib_mix" => { "broad" => 1 })
      end

      it "has no pen cards without pens" do
        add_ink(user)

        expect(types(recap_for)).not_to include("pens", "nib_mix", "pens_in_community")
      end
    end

    describe "pens in the community" do
      it "shows the most and least owned pen models with their owners" do
        safari = create(:pens_model, brand: "Lamy", model: "Safari")
        custom = create(:pens_model, brand: "Pilot", model: "Custom 823")
        mine = pen_of_model(user, safari)
        rare = pen_of_model(user, custom)
        add_ink(user)
        2.times { pen_of_model(member, safari) }
        pen_of_model(member(spam: true), safari)

        expect(card(recap_for, "pens_in_community")).to eq(
          "most_shared" => {
            "name" => "Lamy Safari",
            "owners" => 3,
            "kind" => "model",
            "pens_model_id" => safari.id,
            "collected_pen_id" => mine.id
          },
          "rarest" => {
            "name" => "Pilot Custom 823",
            "owners" => 1,
            "kind" => "model",
            "pens_model_id" => custom.id,
            "collected_pen_id" => rare.id
          }
        )
      end

      it "falls back to the brand of pens without a model and skips unknown brands" do
        brand = create(:pens_brand, name: "Pilot")
        model = create(:pens_model, brand: "Pilot", model: "Kakuno", pen_brand: brand)
        pen = add_pen(user, brand: " pilot", model: "Something")
        add_pen(user, brand: "Unknown", model: "Pen")
        2.times { pen_of_model(member, model) }

        expect(card(recap_for, "pens_in_community")).to eq(
          "most_shared" => {
            "name" => "Pilot",
            "owners" => 2,
            "kind" => "brand",
            "pens_brand_id" => brand.id,
            "collected_pen_id" => pen.id
          }
        )

        other = member
        add_pen(other, brand: "Unknown")
        expect(types(recap_for(other))).not_to include("pens_in_community")
      end

      it "has no card when nobody owns a pen of the brand's models" do
        create(:pens_model, brand: "Pilot", model: "Kakuno", pen_brand: create(:pens_brand))
        add_pen(user, brand: "Pilot", model: "Something")

        expect(types(recap_for)).to include("pens")
        expect(types(recap_for)).not_to include("pens_in_community")
      end
    end

    describe "still with you" do
      it "shows the oldest item still in the collection of an existing member" do
        add_ink(user, at: Time.utc(2017, 1, 1), archived_on: Date.new(2020, 1, 1))
        pen = add_pen(user, at: Time.utc(2018, 3, 4), brand: "Lamy", model: "Safari")
        add_ink(user, at: Time.utc(2019, 1, 1))
        add_ink(user)

        expect(card(recap_for, "still_with_you")).to eq(
          "item" => "pen",
          "since" => "2018-03-04",
          "name" => "Lamy Safari",
          "collected_pen_id" => pen.id
        )
      end

      it "has no card for new members or without items from before the year" do
        add_ink(user)
        expect(types(recap_for)).not_to include("still_with_you")

        newcomer = member(created_at: Time.utc(2026, 1, 1))
        add_ink(newcomer, at: Time.utc(2026, 1, 1))
        expect(types(recap_for(newcomer))).not_to include("still_with_you")
      end
    end

    describe "milestone" do
      it "shows the highest milestone crossed in the year with its ink" do
        8.times { old_ink(user) }
        old_ink(user, archived_on: Date.new(2020, 1, 1))
        Array.new(16) { |day| add_ink(user, at: Time.utc(2026, 2, day + 1)) }
        tenth = user.collected_inks.order(:created_at, :id)[9]
        twenty_fifth = user.collected_inks.order(:created_at, :id)[24]

        milestone = card(recap_for, "milestone")

        expect(milestone).to include("count" => 25)
        expect(milestone["ink"]).to include("collected_ink_id" => twenty_fifth.id)
        expect(milestone["ink"]["collected_ink_id"]).not_to eq(tenth.id)
      end

      it "has no milestone when none was crossed or for new members" do
        10.times { old_ink(user) }
        add_ink(user)
        expect(types(recap_for)).not_to include("milestone")

        newcomer = member(created_at: Time.utc(2026, 1, 1))
        10.times { add_ink(newcomer) }
        expect(types(recap_for(newcomer))).not_to include("milestone")
      end
    end
  end

  describe "contributions" do
    it "counts the reviews a member added and the loves they got" do
      review = create(:ink_review, approved_at: Time.utc(2026, 6, 2))
      submit_review(user, review:)
      create(:ink_review_love, ink_review: review, user: member, created_at: Time.utc(2026, 6, 3))
      create(:ink_review_love, ink_review: review, user:, created_at: Time.utc(2026, 6, 3))

      expect(card(recap_for, "reviews")).to eq(
        "submitted" => 1,
        "added" => 1,
        "inks" => 1,
        "first_review_inks" => 1,
        "loves_received" => 1
      )
    end

    it "shows the submissions when none were approved and nothing without submissions" do
      submit_review(user)
      expect(card(recap_for, "reviews")).to eq("submitted" => 1)

      other = member
      add_ink(other)
      expect(types(recap_for(other))).not_to include("reviews")
    end

    it "counts the catalogue edits and the other members whose collections have those inks" do
      cluster = create(:macro_cluster)
      edit_catalogue(user, cluster)
      edit_catalogue(user, cluster, manual_ink_name: "Fixed")
      edit_catalogue(user, create(:brand_cluster))
      clustered_ink(user, cluster)
      2.times { clustered_ink(member, cluster) }
      clustered_ink(member, cluster, private: true)

      expect(card(recap_for, "catalogue")).to eq(
        "items" => 2,
        "ink_descriptions" => 1,
        "first_ink_descriptions" => 1,
        "brand_descriptions" => 1,
        "first_brand_descriptions" => 1,
        "name_fixes" => 1,
        "reach" => 2
      )
    end

    it "has no catalogue card without edits" do
      add_ink(user)

      expect(types(recap_for)).not_to include("catalogue")
    end

    it "lists the inks the member was first to add to FPC" do
      cluster = create(:macro_cluster, brand_name: "New", line_name: "", ink_name: "Ink")
      first = clustered_ink(user, cluster, at: Time.utc(2026, 2, 1))
      3.times { clustered_ink(member, cluster, at: Time.utc(2026, 3, 1)) }

      expect(card(recap_for, "first_on_fpc")).to eq(
        "inks" => 1,
        "members_since" => 3,
        "examples" => [
          {
            "name" => "New Ink",
            "collected_ink_id" => first.id,
            "macro_cluster_id" => cluster.id,
            "hex" => "#40e0d0",
            "members_since" => 3
          }
        ]
      )
    end

    it "leaves out the members who followed when nobody added the ink after the member" do
      cluster = create(:macro_cluster, brand_name: "New", line_name: "", ink_name: "Ink")
      first = clustered_ink(user, cluster, at: Time.utc(2026, 2, 1))
      clustered_ink(member, cluster, at: Time.utc(2026, 11, 13))

      expect(card(recap_for, "first_on_fpc")).to eq(
        "inks" => 1,
        "examples" => [
          {
            "name" => "New Ink",
            "collected_ink_id" => first.id,
            "macro_cluster_id" => cluster.id,
            "hex" => "#40e0d0"
          }
        ]
      )
    end

    it "has no first on FPC card when another member added the ink first" do
      cluster = create(:macro_cluster)
      clustered_ink(member, cluster, at: Time.utc(2026, 1, 1))
      clustered_ink(user, cluster, at: Time.utc(2026, 2, 1))

      expect(types(recap_for)).not_to include("first_on_fpc")
    end

    it "counts loves given and problems reported" do
      create(:ink_review_love, user:, created_at: Time.utc(2026, 6, 3))
      create(:error_report, user:, created_at: Time.utc(2026, 6, 3))

      expect(card(recap_for, "loves_and_reports")).to eq("loves_given" => 1, "error_reports" => 1)
    end

    it "gives contributors the badge with the number of members who improved FPC" do
      create(:error_report, user:, created_at: Time.utc(2026, 6, 3))

      expect(card(recap_for, "contributor")).to eq("members" => 274)

      community["built_by_the_community"].delete("contributors")
      cohort.update!(community:)
      expect(types(recap_for)).not_to include("contributor")
    end

    it "has no contribution cards for members who did not contribute" do
      clustered_ink(user, create(:macro_cluster), at: Time.utc(2026, 2, 1))
      run_suggester(user)

      expect(types(recap_for, "contributions")).to eq(["first_on_fpc"])
    end
  end

  describe "rankings" do
    it "ranks fills, distinct inks and usage days, but not the days with ink" do
      cohort.update!(
        distributions: {
          "fills" => {
            "n" => 100,
            "hist" => [[1, 75], [3, 25]]
          },
          "distinct_inks_filled" => {
            "n" => 100,
            "hist" => [[1, 95], [2, 5]]
          },
          "usage_days" => {
            "n" => 100,
            "hist" => [[1, 90], [10, 9], [20, 1]]
          },
          "active_days" => {
            "n" => 100,
            "hist" => [[1, 99], [12, 1]]
          }
        }
      )
      ink = old_ink(user)
      pen = old_pen(user)
      first = fill(user, ink:, pen:, on: Date.new(2026, 3, 1))
      second = fill(user, pen:, on: Date.new(2026, 3, 1))
      fill(user, ink:, pen:, on: Date.new(2026, 3, 2))
      [first, second].each { |filled| use_on_days(filled, 10) }

      expect(cards(recap_for, "rankings")).to eq(
        [
          { "type" => "ranking", "values" => { "metric" => "fills", "bucket" => 25 } },
          {
            "type" => "ranking",
            "values" => {
              "metric" => "distinct_inks_filled",
              "bucket" => 5
            }
          },
          { "type" => "ranking", "values" => { "metric" => "usage_days", "bucket" => 10 } }
        ]
      )
    end

    it "ranks against the histograms of a reloaded cohort" do
      cohort.update!(
        distributions: {
          "fills" => {
            "n" => 10,
            "hist" => [[1, 5], [3, 3], [9, 2]]
          }
        }
      )
      ink = old_ink(user)
      9.times { fill(user, ink:, on: Date.new(2026, 3, 1)) }

      expect(cards(recap_for, "rankings")).to eq(
        [{ "type" => "ranking", "values" => { "metric" => "fills", "bucket" => 25 } }]
      )
    end

    it "stores the rankings of a member who hid them, so they come back when shown again" do
      user.update!(preferences: { "year_in_review_rankings" => false })
      cohort.update!(distributions: { "fills" => { "n" => 10, "hist" => [[1, 9], [5, 1]] } })
      5.times { fill(user, on: Date.new(2026, 3, 1)) }

      expect(cards(recap_for, "rankings")).to eq(
        [{ "type" => "ranking", "values" => { "metric" => "fills", "bucket" => 10 } }]
      )
    end

    it "has no badge below the top half" do
      cohort.update!(distributions: { "fills" => { "n" => 10, "hist" => [[1, 9], [5, 1]] } })
      fill(user, on: Date.new(2026, 3, 1))

      expect(cards(recap_for, "rankings")).to eq([])
    end
  end

  describe "profiles" do
    def with_collection(member)
      3.times { old_ink(member) }
      member
    end

    it "sorts members by what they did, writers first" do
      writer = with_collection(member)
      use_on_days(fill(writer, on: Date.new(2026, 3, 1)), 10)
      filler = with_collection(member)
      fills_of(filler, 3)
      light_filler = with_collection(member)
      fill(light_filler, on: Date.new(2026, 3, 1))
      cleaner = with_collection(member)
      fill(cleaner, on: Date.new(2025, 3, 1), archived_on: Date.new(2026, 3, 1))
      newcomer = member(created_at: Time.utc(2026, 1, 1))
      4.times do
        add_ink(
          newcomer,
          brand_name: "Diamine",
          micro_cluster: create(:micro_cluster, macro_cluster: create(:macro_cluster))
        )
      end
      collector = with_collection(member)
      add_ink(collector)
      archiver = with_collection(member)
      old_pen(archiver, archived_on: Date.new(2026, 3, 1))
      asker = with_collection(member)
      run_suggester(asker)

      profiles =
        [
          writer,
          filler,
          light_filler,
          cleaner,
          newcomer,
          collector,
          archiver,
          asker
        ].map { |person| recap_for(person).profile }

      expect(profiles).to eq(%w[P1 P2 P3 P3 P4 P5 P6 P7])
    end

    it "gives members with fewer than four content cards the welcome layout" do
      newcomer = member(created_at: Time.utc(2026, 1, 1))
      add_pen(newcomer, nib: "")

      recap = recap_for(newcomer)

      expect(types(recap)).to eq(%w[intro days_with_ink catalogued_so_far pens])
      expect(recap.profile).to eq("welcome")
      expect(recap.data["activity_profile"]).to eq("P4")
    end
  end

  describe "share data" do
    let(:secret) { { brand_name: "Zzsecretbrand", line_name: "", color: "#abcdef", private: true } }

    def secret_ink(user, name, at:, **attributes)
      add_ink(user, at:, ink_name: name, **secret, **attributes)
    end

    it "names and colours only public inks, while the private recap shows the private ones" do
      brand = create(:brand_cluster, name: "Zzsecretbrand")
      secret_cluster =
        create(
          :macro_cluster,
          brand_name: "Zzsecretbrand",
          line_name: "",
          ink_name: "Hushhush",
          brand_cluster: brand
        )
      oldest = secret_ink(user, "Hushhush", at: Time.utc(2017, 1, 1))
      3.times { |n| secret_ink(user, "Hushhush #{n}", at: Time.utc(2018, 1, 1)) }
      public_inks =
        %w[Oxblood Ancient\ Copper].map do |name|
          old_ink(user, brand_name: "Diamine", ink_name: name)
        end
      writers_blood = old_ink(user, brand_name: "Diamine", ink_name: "Writer's Blood")
      2.times do |n|
        add_ink(user, brand_name: "Sailor", ink_name: "Shikiori #{n}", at: Time.utc(2026, 2, 1))
      end
      tenth =
        secret_ink(
          user,
          "Hushhush Ten",
          at: Time.utc(2026, 3, 1),
          micro_cluster: create(:micro_cluster, macro_cluster: secret_cluster)
        )
      pen = old_pen(user, brand: "Lamy", model: "Safari")
      secret_fill = fill(user, ink: oldest, pen:, on: Date.new(2026, 3, 1))
      2.times { fill(user, ink: oldest, pen:, on: Date.new(2026, 3, 2)) }
      public_fill = fill(user, ink: public_inks.first, on: Date.new(2026, 3, 3))
      fill(user, ink: public_inks.first, on: Date.new(2026, 3, 4))
      use_on_days(secret_fill, 12)
      use_on_days(public_fill, 10, from: Date.new(2026, 6, 1))

      recap = recap_for
      private_json = recap.data.to_json
      share_json = recap.share_data.to_json.downcase

      expect(private_json).to include("Zzsecretbrand", "Hushhush", "#abcdef")
      expect(card(recap, "milestone")["ink"]).to include("collected_ink_id" => tenth.id)
      %w[zzsecretbrand hushhush abcdef].each do |secret_text|
        expect(share_json).not_to include(secret_text)
      end
      expect(share_json).not_to include("dry time")

      share = recap.share_data
      expect(card(recap, "favourites", data: share)).to eq(
        "ink" => {
          "name" => "Diamine Oxblood",
          "collected_ink_id" => public_inks.first.id,
          "hex" => "#40e0d0",
          "fills" => 2
        }
      )
      expect(card(recap, "writing_days", data: share)["top_pairing"]).to eq(
        "ink" => {
          "name" => "Diamine Oxblood",
          "collected_ink_id" => public_inks.first.id,
          "hex" => "#40e0d0"
        },
        "days" => 10
      )
      expect(card(recap, "top_brand", data: share)).to include(
        "brand" => "Diamine",
        "inks" => 3,
        "collected_ink_id" => public_inks.first.id,
        "collected_ink_ids" => [*public_inks, writers_blood].map(&:id).sort
      )
      expect(card(recap, "top_brand")).to include("brand" => "Zzsecretbrand")
      expect(card(recap, "top_brand")).not_to have_key("collected_ink_ids")
      expect(card(recap, "palette", data: share)["swatches"]).to eq(
        [{ "hex" => "#40e0d0", "collected_ink_id" => public_inks.first.id }]
      )
      expect(card(recap, "still_with_you", data: share)).to include(
        "item" => "ink",
        "collected_ink_id" => public_inks.first.id
      )
      expect(card(recap, "milestone", data: share)).to eq("count" => 10)
      expect(card(recap, "first_on_fpc", data: share)).to eq("inks" => 1)
      expect(card(recap, "collection", data: share)).to eq(card(recap, "collection"))
    end

    it "leaves out the top pairing when every ink used is private" do
      filled =
        fill(
          user,
          ink: secret_ink(user, "Hushhush", at: Time.utc(2019, 1, 1)),
          on: Date.new(2026, 3, 1)
        )
      use_on_days(filled, 10)

      recap = recap_for

      expect(card(recap, "writing_days")["top_pairing"]["ink"]).to include(
        "name" => "Zzsecretbrand Hushhush"
      )
      expect(card(recap, "writing_days", data: recap.share_data)).to eq(
        "days" => 10,
        "longest_streak" => 10,
        "records" => 10
      )
    end

    it "keeps the favourite pen in one place and names no other pen" do
      pen = add_pen(user, at: Time.utc(2018, 1, 1), brand: "Lamy", model: "Safari")
      kakuno = create(:pens_model, brand: "Pilot", model: "Kakuno")
      other_pen = pen_of_model(user, kakuno, brand: "Pilot", model: "Kakuno")
      ink = old_ink(user)
      filled = fill(user, ink:, pen: other_pen, on: Date.new(2026, 3, 1))
      2.times { fill(user, ink:, pen:, on: Date.new(2026, 3, 1)) }
      use_on_days(filled, 10)

      recap = recap_for

      expect(recap.share_data["favourite_pen"]).to eq(
        "name" => "Lamy Safari",
        "collected_pen_id" => pen.id,
        "fills" => 2
      )
      expect(recap.share_data["sections"].to_json).not_to include("Lamy", "Kakuno")
      expect(card(recap, "still_with_you")).to include("item" => "pen", "name" => "Lamy Safari")
      expect(card(recap, "pens_in_community")["most_shared"]).to include("name" => "Pilot Kakuno")
      expect(card(recap, "writing_days")["top_pairing"]["pen"]).to include("name" => "Pilot Kakuno")
    end

    it "falls back to the newest pen without fills, and has no pen without pens" do
      old_pen(user, brand: "Lamy", model: "Safari")
      newest = add_pen(user, brand: "Pilot", model: "Kakuno")
      add_pen(user, brand: "Sailor", model: "Pro Gear", archived_on: Date.new(2026, 8, 1))

      expect(recap_for.share_data["favourite_pen"]).to eq(
        "name" => "Pilot Kakuno",
        "collected_pen_id" => newest.id
      )

      other = member
      add_ink(other)
      expect(recap_for(other).share_data).not_to have_key("favourite_pen")
    end
  end

  describe "features to try" do
    it "freezes the member's tips in the private data and never in the share data" do
      cluster = create(:macro_cluster, brand_cluster: create(:brand_cluster))
      old_ink(user, micro_cluster: create(:micro_cluster, macro_cluster: cluster))
      add_pen(user)

      recap = recap_for
      expected =
        YearInReview::Tips
          .new(window: YearInReview::Window.for_cohort(cohort), user_ids: [user.id])
          .perform
          .fetch(user.id)
          .map(&:as_json)

      expect(recap.data["discover"]).to eq(expected)
      expect(recap.data["discover"].map { |tip| tip["key"] }).to include("write_description")
      expect(recap.share_data).not_to have_key("discover")
      share_json = recap.share_data.to_json
      expect(share_json).not_to include("\"lane\"", "\"check\"", "write_description")
      YearInReview::Tip::DEFINITIONS.each_value do |definition|
        expect(share_json).not_to include(definition[:title])
      end
    end

    it "stores an empty list for a member with nothing left to try" do
      user.update!(name: "Moni", preferences: { "dashboard_widgets" => [] })
      ink = add_ink(user)
      pen = add_pen(user)
      fill(user, ink:, pen:, on: Date.new(2020, 1, 1), archived_on: Date.new(2020, 2, 1))
      fill(user, ink:, pen:, on: Date.new(2020, 2, 1), archived_on: Date.new(2020, 3, 1))
      run_suggester(user, at: Time.utc(2025, 1, 1))
      create(:ink_review_love, user:)
      create(:error_report, user:)

      expect(recap_for.data["discover"]).to eq([])
    end
  end
end
