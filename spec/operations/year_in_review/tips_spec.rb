require "rails_helper"
require "active_record/testing/query_assertions"

describe YearInReview::Tips do
  include RSpec::Rails::MinitestAssertionAdapter
  include ActiveSupport::Testing::Assertions
  include ActiveRecord::Assertions::QueryAssertions
  include YearInReviewHelpers

  let(:window) { YearInReview::Window.new(year: 2026, cutoff_on: Date.new(2026, 11, 13)) }
  let(:user) { member(name: "Moni") }

  def eligible_tips(member = user)
    described_class.new(window:, user_ids: [member.id]).eligible.fetch(member.id)
  end

  def keys(member = user) = eligible_tips(member).map(&:key)

  def tip(key, member = user) = eligible_tips(member).find { |entry| entry.key == key }

  def chosen(member = user)
    described_class.new(window:, user_ids: [member.id]).perform.fetch(member.id)
  end

  def stored(member = user) = chosen(member).map(&:as_json)

  def relevant(member = user, tips = stored(member))
    described_class.still_relevant(member.reload, tips)
  end

  def inks(member, count, **attributes)
    rows =
      Array.new(count) do |index|
        {
          user_id: member.id,
          brand_name: "Bulk",
          ink_name: "Ink #{index}",
          kind: "bottle",
          created_at: Time.utc(2019, 1, 1),
          updated_at: Time.utc(2019, 1, 1),
          **attributes
        }
      end
    CollectedInk.insert_all!(rows)
  end

  def pens(member, count, **attributes)
    rows =
      Array.new(count) do |index|
        {
          user_id: member.id,
          brand: "Bulk",
          model: "Pen #{index}",
          created_at: Time.utc(2019, 1, 1),
          updated_at: Time.utc(2019, 1, 1),
          **attributes
        }
      end
    CollectedPen.insert_all!(rows)
  end

  def catalogue_ink(
    member,
    cluster = create(:macro_cluster, brand_cluster:),
    at: Time.utc(2019, 1, 1),
    **attributes
  )
    add_ink(
      member,
      at:,
      micro_cluster: create(:micro_cluster, macro_cluster: cluster),
      **attributes
    )
  end

  def brand_cluster = @brand_cluster ||= create(:brand_cluster)

  def pen_and_ink(member = user)
    old_pen(member)
    old_ink(member)
  end

  describe "lane: get more from your collection" do
    it "suggests adding pens to a member with inks only" do
      old_ink(user)

      expect(keys).to include("add_pens")
      expect(keys).not_to include("add_inks", "first_fill", "suggester")
    end

    it "suggests adding inks to a member with pens only" do
      old_pen(user)

      expect(keys).to include("add_inks")
      expect(keys).not_to include("add_pens", "first_fill", "suggester")
    end

    it "suggests neither half to a member with archived pens and inks" do
      old_ink(user, archived_on: Date.new(2025, 1, 1))
      old_pen(user, archived_on: Date.new(2025, 1, 1))

      expect(keys).not_to include("add_pens", "add_inks", "first_fill", "suggester")
    end

    it "suggests the first fill to a member with active pens and inks who never logged one" do
      pen_and_ink

      expect(keys).to include("first_fill")
    end

    it "does not suggest the first fill when the pens are all archived" do
      old_ink(user)
      old_pen(user, archived_on: Date.new(2025, 1, 1))

      expect(keys).not_to include("first_fill")
    end

    it "does not suggest the first fill once a fill exists" do
      fill(user, on: Date.new(2021, 1, 1))

      expect(keys).not_to include("first_fill")
    end

    it "suggests usage logging with the pen of the latest fill of the year" do
      fill(user, on: Date.new(2026, 2, 1), pen: old_pen(user, brand: "Pilot", model: "Custom 74"))
      fill(user, on: Date.new(2026, 5, 1), pen: old_pen(user, brand: "Lamy", model: "Safari"))
      fill(user, on: Date.new(2026, 12, 1), pen: old_pen(user, brand: "Sailor", model: "1911"))

      expect(tip("usage_logging").values).to eq("pen" => "Lamy Safari", "fills" => 2)
    end

    it "never suggests usage logging without a fill in the year" do
      fill(user, on: Date.new(2025, 12, 31))

      expect(keys).not_to include("usage_logging")
    end

    it "does not suggest usage logging to a member who logged usage before" do
      currently_inked = fill(user, on: Date.new(2026, 5, 1))
      use(fill(user, on: Date.new(2020, 1, 1)), on: Date.new(2020, 1, 2))

      expect(keys).not_to include("usage_logging")

      use(currently_inked, on: Date.new(2026, 5, 2))
      expect(keys).not_to include("usage_logging")
    end

    it "suggests cleaning a pen to a member who never cleaned one" do
      fill(user, on: Date.new(2026, 5, 1))

      expect(keys).to include("clean_pen")
      expect(keys).not_to include("refill")
    end

    it "suggests the refill once a pen was cleaned and no pairing was inked twice" do
      fill(user, on: Date.new(2026, 5, 1), archived_on: Date.new(2026, 6, 1))
      fill(user, on: Date.new(2026, 7, 1))

      expect(keys).to include("refill")
      expect(keys).not_to include("clean_pen")
    end

    it "suggests neither cleaning nor the refill after a pairing was inked twice" do
      ink = old_ink(user)
      pen = old_pen(user)
      fill(user, ink:, pen:, on: Date.new(2026, 5, 1), archived_on: Date.new(2026, 6, 1))
      fill(user, ink:, pen:, on: Date.new(2026, 6, 1))

      expect(keys).not_to include("clean_pen", "refill")
    end

    it "suggests the suggester only with active pens and inks and no run" do
      pen_and_ink

      expect(keys).to include("suggester")

      run_suggester(user, state: AgentLog::REJECTED)
      expect(keys).not_to include("suggester")
    end

    it "suggests tags from 20 active inks and names the count" do
      inks(user, 20)
      inks(user, 3, archived_on: Date.new(2025, 1, 1))

      expect(tip("tags").values).to eq("inks" => 20)
    end

    it "does not suggest tags below 20 active inks or once an ink is tagged" do
      inks(user, 19)
      inks(user, 3, archived_on: Date.new(2025, 1, 1))
      expect(keys).not_to include("tags")

      old_ink(user, tags_as_string: "shimmer")
      expect(keys).not_to include("tags")
    end

    it "suggests archiving inks from 10 inks and pens from 5 pens when none were archived" do
      inks(user, 10)
      pens(user, 5)

      expect(keys).to include("archive_inks", "archive_pens")
    end

    it "does not suggest archiving below the thresholds" do
      inks(user, 9)
      pens(user, 4)

      expect(keys).not_to include("archive_inks", "archive_pens")
    end

    it "does not suggest archiving to a member who archived before" do
      inks(user, 10)
      pens(user, 5)
      old_ink(user, archived_on: Date.new(2020, 1, 1))
      old_pen(user, archived_on: Date.new(2020, 1, 1))

      expect(keys).not_to include("archive_inks", "archive_pens")
    end

    it "orders the lane by the funnel" do
      fill(user, on: Date.new(2026, 5, 1))
      inks(user, 25)
      pens(user, 5)

      collection = eligible_tips.select { |entry| entry.lane == "collection" }.map(&:key)
      expect(collection).to eq(%w[usage_logging clean_pen suggester tags archive_inks archive_pens])
    end
  end

  describe "lane: help the community" do
    it "suggests describing the member's most filled ink of the year that lacks a description" do
      described = create(:macro_cluster, brand_cluster:, description: "Lovely")
      newest = catalogue_ink(user, at: Time.utc(2026, 9, 1))
      favourite = create(:macro_cluster, brand_cluster:, brand_name: "Diamine", ink_name: "Oxblood")
      2.times { fill(user, ink: catalogue_ink(user, favourite), on: Date.new(2026, 3, 1)) }
      3.times { fill(user, ink: catalogue_ink(user, described), on: Date.new(2026, 3, 1)) }
      4.times { fill(user, ink: newest, on: Date.new(2025, 3, 1)) }

      expect(tip("write_description").values).to eq(
        "macro_cluster_id" => favourite.id,
        "brand_cluster_id" => brand_cluster.id,
        "ink" => "Diamine line_name Oxblood",
        "fills" => 2
      )
      expect(tip("write_description").text).to start_with(
        "Diamine line_name Oxblood doesn't have a description yet."
      )
      expect(tip("write_description").links.first.path).to eq(
        "/brands/#{brand_cluster.id}/inks/#{favourite.id}/edit"
      )
    end

    it "falls back to the newest active ink without a description" do
      catalogue_ink(user, at: Time.utc(2021, 1, 1))
      newer = catalogue_ink(user, at: Time.utc(2024, 1, 1))
      catalogue_ink(user, at: Time.utc(2025, 1, 1), archived_on: Date.new(2025, 6, 1))

      expect(tip("write_description").values).to include(
        "macro_cluster_id" => newer.micro_cluster.macro_cluster_id,
        "fills" => 0
      )
    end

    it "ignores inks without a brand, in ignored clusters or archived" do
      catalogue_ink(user, create(:macro_cluster))
      ignored =
        create(:micro_cluster, macro_cluster: create(:macro_cluster, brand_cluster:), ignored: true)
      old_ink(user, micro_cluster: ignored)
      catalogue_ink(user, archived_on: Date.new(2026, 1, 1))
      old_ink(user)

      expect(keys).not_to include("write_description", "submit_review", "fix_ink_data")
    end

    it "does not suggest a description to a member who wrote one" do
      catalogue_ink(user)
      edit_catalogue(user, create(:macro_cluster), at: Time.utc(2022, 1, 1))

      expect(keys).not_to include("write_description")
      expect(keys).to include("submit_review", "fix_ink_data")
    end

    it "suggests a review for an ink whose only reviews were rejected" do
      reviewed = create(:macro_cluster, brand_cluster:)
      create(:ink_review, macro_cluster: reviewed)
      rejected = create(:macro_cluster, brand_cluster:)
      create(:ink_review, macro_cluster: rejected, rejected_at: Time.utc(2026, 1, 1))
      2.times { fill(user, ink: catalogue_ink(user, reviewed), on: Date.new(2026, 3, 1)) }
      fill(user, ink: catalogue_ink(user, rejected), on: Date.new(2026, 3, 1))

      expect(tip("submit_review").values).to include("macro_cluster_id" => rejected.id)
      expect(tip("submit_review").links.map(&:path)).to eq(
        ["/brands/#{brand_cluster.id}/inks/#{rejected.id}", "/reviews/my_missing"]
      )
    end

    it "does not suggest a review to a member who submitted one" do
      catalogue_ink(user)
      submit_review(user, at: Time.utc(2021, 1, 1))

      expect(keys).not_to include("submit_review")
    end

    it "still suggests a review to a member whose only submissions were automatic" do
      catalogue_ink(user)
      submit_review(user, extra_data: { "explanation" => "Found on YouTube" })

      expect(keys).to include("submit_review")
    end

    it "suggests fixing the data of the member's most filled cluster, even an archived ink's" do
      archived = catalogue_ink(user, archived_on: Date.new(2026, 10, 1))
      catalogue_ink(user, at: Time.utc(2026, 9, 1))
      2.times { fill(user, ink: archived, on: Date.new(2026, 3, 1)) }
      cluster = archived.micro_cluster.macro_cluster

      expect(tip("fix_ink_data").values).to include("macro_cluster_id" => cluster.id, "fills" => 2)
      expect(tip("fix_ink_data").links.map(&:path)).to eq(
        [
          "/brands/#{brand_cluster.id}/inks/#{cluster.id}/edit_name",
          "/brands/#{brand_cluster.id}/inks/#{cluster.id}/edit_colors"
        ]
      )
    end

    it "falls back to the newest active ink's cluster for the data fix" do
      catalogue_ink(user, at: Time.utc(2021, 1, 1))
      newest = catalogue_ink(user, at: Time.utc(2025, 1, 1))

      expect(tip("fix_ink_data").values).to include(
        "macro_cluster_id" => newest.micro_cluster.macro_cluster_id
      )
    end

    it "does not suggest a data fix to a member who fixed a name or colours" do
      catalogue_ink(user)
      edit_catalogue(user, create(:macro_cluster), manual_ink_name: "Better")

      expect(keys).not_to include("fix_ink_data")
      expect(keys).to include("write_description")
    end

    it "orders the lane description, review, data" do
      catalogue_ink(user)

      community = eligible_tips.select { |entry| entry.lane == "community" }.map(&:key)
      expect(community).to eq(%w[write_description submit_review fix_ink_data])
    end
  end

  describe "lane: make FPC yours" do
    it "suggests a public name to a member without one" do
      anonymous = member

      expect(keys(anonymous)).to include("public_name")
      expect(keys).not_to include("public_name")
    end

    it "suggests the dashboard until it was customised" do
      expect(keys).to include("dashboard")

      user.update!(preferences: { "dashboard_widgets" => [] })
      expect(keys).not_to include("dashboard")
    end

    it "suggests hiding columns from 20 active inks until a column was hidden" do
      inks(user, 19)
      expect(keys).not_to include("hidden_columns")

      inks(user, 1)
      expect(keys).to include("hidden_columns")

      user.update!(preferences: { "collected_pens_cards_hidden_fields" => ["nib"] })
      expect(keys).not_to include("hidden_columns")
    end

    it "suggests the API from 100 active inks until a token exists" do
      inks(user, 99)
      inks(user, 5, archived_on: Date.new(2025, 1, 1))
      expect(keys).not_to include("api")

      inks(user, 1)
      expect(keys).to include("api")

      create(:authentication_token, user:)
      expect(keys).not_to include("api")
    end

    it "suggests the new features until the member used them" do
      expect(keys).to include("love_reviews", "report_problem")

      create(:ink_review_love, user:)
      create(:error_report, user:)
      expect(keys).not_to include("love_reviews", "report_problem")
    end

    it "mentions the CSV export from 50 active inks" do
      inks(user, 49)
      expect(keys).not_to include("csv_export")

      inks(user, 1)
      expect(tip("csv_export").check).to be_nil
    end

    it "orders the lane profile first, then the newer features, and the did-you-know last" do
      anonymous = member
      inks(anonymous, 100)

      yours = eligible_tips(anonymous).select { |entry| entry.lane == "yours" }.map(&:key)
      expect(yours).to eq(
        %w[public_name love_reviews report_problem dashboard hidden_columns api csv_export]
      )
    end
  end

  describe "exclusions" do
    it "never suggests an import, not even to a patron with a large collection" do
      patron = member(patron: true)
      inks(patron, 120)
      pens(patron, 10)

      paths = eligible_tips(patron).flat_map(&:links).map(&:path)
      expect(paths).not_to include(a_string_matching(/import/))
      expect(paths).not_to include(a_string_matching(%r{\A/admins}))
    end

    it "gives an admin the same tips as anybody else" do
      admin = member(name: "Owner", admin: true)
      catalogue_ink(admin)
      catalogue_ink(user)

      expect(keys(admin)).to eq(keys)
    end
  end

  describe "#perform" do
    it "shows one tip per lane first and fills up to six in turns" do
      anonymous = member
      fill(anonymous, ink: catalogue_ink(anonymous), on: Date.new(2026, 5, 1))
      inks(anonymous, 25)

      expect(chosen(anonymous).map(&:key)).to eq(
        %w[usage_logging write_description public_name clean_pen submit_review love_reviews]
      )
    end

    it "fills the places of a short lane from the other lanes" do
      old_ink(user)
      pens(user, 5)

      expect(chosen.map(&:key)).to eq(
        %w[first_fill love_reviews suggester report_problem archive_pens dashboard]
      )
    end

    it "keeps the scoped result equal to the member's entry in the full result" do
      other = member
      shared = create(:macro_cluster, brand_cluster:)
      own = create(:macro_cluster, brand_cluster:)
      fill(user, ink: catalogue_ink(user, own), on: Date.new(2026, 3, 1))
      fill(user, ink: catalogue_ink(user, shared), on: Date.new(2026, 3, 2))
      3.times { fill(other, ink: catalogue_ink(other, shared), on: Date.new(2026, 3, 1)) }
      edit_catalogue(other, create(:macro_cluster))
      create(:ink_review_love, user: other)

      everyone = described_class.new(window:).perform

      expect(everyone.keys).to contain_exactly(user.id, other.id)
      [user, other].each do |member|
        expect(everyone.fetch(member.id).map(&:as_json)).to eq(stored(member))
      end
    end
  end

  describe ".still_relevant" do
    it "keeps the stored tips while nothing changed" do
      pen_and_ink

      expect(relevant.tips.map(&:as_json)).to eq(stored)
      expect(relevant).not_to be_empty_state
    end

    it "drops the tips whose feature the member used since and keeps one per lane first" do
      anonymous = member
      fill(anonymous, ink: catalogue_ink(anonymous), on: Date.new(2026, 5, 1))
      inks(anonymous, 25)
      tips = stored(anonymous)

      use(CurrentlyInked.find_by!(user: anonymous), on: Date.new(2026, 12, 1))
      anonymous.update!(name: "Moni")

      result = relevant(anonymous, tips)
      expect(result.tips.map(&:key)).to eq(
        %w[clean_pen write_description love_reviews submit_review]
      )
      expect(result.shown.map(&:lane)).to eq(%w[collection community yours])
      expect(result.more.map(&:key)).to eq(%w[submit_review])
    end

    it "drops the description tip once anybody described the ink" do
      cluster = create(:macro_cluster, brand_cluster:)
      catalogue_ink(user, cluster)
      tips = stored

      cluster.update!(description: "Written by someone else")

      expect(relevant(user, tips).tips.map(&:key)).not_to include("write_description")
    end

    it "drops the description tip once the member described any ink" do
      catalogue_ink(user)
      tips = stored

      edit_catalogue(user, create(:macro_cluster))

      expect(relevant(user, tips).tips.map(&:key)).not_to include("write_description")
    end

    it "drops the review tip once the ink got a review that is not rejected" do
      cluster = create(:macro_cluster, brand_cluster:)
      catalogue_ink(user, cluster)
      tips = stored

      create(:ink_review, macro_cluster: cluster)

      expect(relevant(user, tips).tips.map(&:key)).not_to include("submit_review")
    end

    it "drops the ink tips once their cluster is gone" do
      cluster = create(:macro_cluster, brand_cluster:)
      catalogue_ink(user, cluster)
      tips = stored

      cluster.destroy!

      expect(relevant(user, tips).tips.map(&:key)).not_to include(
        "write_description",
        "submit_review",
        "fix_ink_data"
      )
    end

    it "checks up to six stored tips in one query" do
      fill(user, ink: catalogue_ink(user), on: Date.new(2026, 5, 1))
      inks(user, 25)
      tips = stored
      user.reload

      expect(tips.size).to eq(6)
      assert_queries_match(/SELECT/, count: 1) { described_class.still_relevant(user, tips) }
    end

    it "checks the profile, dashboard and columns without a query" do
      current = user
      tips =
        %w[public_name dashboard hidden_columns csv_export].map do |key|
          YearInReview::Tip.build(key).as_json
        end

      assert_queries_match(/SELECT/, count: 0) { described_class.still_relevant(current, tips) }
    end

    it "flags the empty state once every tip was used" do
      old_ink(user)
      user.update!(preferences: { "dashboard_widgets" => [] })
      create(:ink_review_love, user:)
      create(:error_report, user:)
      tips = stored
      expect(tips.map { |entry| entry["key"] }).to include("add_pens")

      old_pen(user)

      expect(relevant(user, tips)).to be_empty_state
    end

    it "flags the empty state when nothing was stored" do
      expect(described_class.still_relevant(user, nil)).to be_empty_state
      expect(described_class.still_relevant(user, [])).to be_empty_state
    end

    it "drops stored tips this version no longer knows" do
      tips = [
        { "key" => "retired_tip", "lane" => "yours", "values" => {}, "check" => "pens" },
        { "key" => "dashboard", "lane" => "yours", "values" => {}, "check" => "retired_check" }
      ]

      expect(described_class.still_relevant(user, tips)).to be_empty_state
    end
  end

  describe ".arrange" do
    def tip_in(lane, key) = YearInReview::Tip.new(key:, lane:, values: {}, check: nil)

    it "takes one tip per lane per round in lane order" do
      tips = [
        tip_in("yours", "c1"),
        tip_in("yours", "c2"),
        tip_in("collection", "a1"),
        tip_in("collection", "a2"),
        tip_in("collection", "a3"),
        tip_in("community", "b1")
      ]

      expect(described_class.arrange(tips).map(&:key)).to eq(%w[a1 b1 c1 a2 c2 a3])
    end
  end
end
