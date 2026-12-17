require "rails_helper"

describe YearInReview::FeatureUse do
  include YearInReviewHelpers

  let(:user) { member }
  let(:other) { member }

  let(:open_cluster) { create(:macro_cluster) }

  def used_at_render?(check, member)
    values = { "macro_cluster_id" => open_cluster.id }
    member.class.where(id: member.id).pick(described_class.stale(check, member, values))
  end

  uses = {
    "pens" => {
      use: ->(member) { old_pen(member) }
    },
    "inks" => {
      use: ->(member) { old_ink(member) }
    },
    "fills" => {
      use: ->(member) { fill(member, on: Date.new(2015, 1, 1)) }
    },
    "cleans" => {
      use: ->(member) { fill(member, on: Date.new(2026, 1, 1), archived_on: Date.new(2026, 2, 1)) },
      near_miss: ->(member) { fill(member, on: Date.new(2026, 1, 1)) }
    },
    "refills" => {
      use: ->(member) do
        ink = old_ink(member)
        pen = old_pen(member)
        2.times { fill(member, ink:, pen:, on: Date.new(2026, 1, 1)) }
      end,
      near_miss: ->(member) do
        ink = old_ink(member)
        fill(member, ink:, on: Date.new(2026, 1, 1))
        fill(member, ink:, on: Date.new(2026, 2, 1))
      end
    },
    "usage" => {
      use: ->(member) { use(fill(member, on: Date.new(2018, 1, 1)), on: Date.new(2018, 1, 2)) },
      near_miss: ->(member) { fill(member, on: Date.new(2026, 1, 1)) }
    },
    "suggester" => {
      use: ->(member) { run_suggester(member, at: Time.utc(2025, 1, 1)) },
      near_miss: ->(member) { create(:agent_log, name: "SpamClassifier", owner: member) }
    },
    "tags" => {
      use: ->(member) { old_ink(member, tags_as_string: "sheen") }
    },
    "archived_inks" => {
      use: ->(member) { old_ink(member, archived_on: Date.new(2020, 1, 1)) },
      near_miss: ->(member) { old_ink(member) }
    },
    "archived_pens" => {
      use: ->(member) { old_pen(member, archived_on: Date.new(2020, 1, 1)) },
      near_miss: ->(member) { old_pen(member) }
    },
    "descriptions" => {
      use: ->(member) { edit_catalogue(member, create(:brand_cluster), at: Time.utc(2023, 7, 1)) },
      near_miss: ->(member) { edit_catalogue(member, create(:macro_cluster), manual_ink_name: "X") }
    },
    "reviews" => {
      use: ->(member) { submit_review(member, at: Time.utc(2022, 1, 1)) },
      near_miss: ->(member) { submit_review(member, extra_data: { "explanation" => nil }) }
    },
    "ink_data" => {
      use: ->(member) do
        edit_catalogue(member, create(:macro_cluster), ignored_colors: ["#000000"])
      end,
      near_miss: ->(member) { edit_catalogue(member) }
    },
    "loves" => {
      use: ->(member) { create(:ink_review_love, user: member) }
    },
    "error_reports" => {
      use: ->(member) { create(:error_report, user: member) }
    },
    "api_tokens" => {
      use: ->(member) { create(:authentication_token, user: member) }
    }
  }

  uses.each do |check, fixtures|
    describe check do
      before do
        instance_exec(user, &fixtures.fetch(:use))
        instance_exec(other, &fixtures[:near_miss]) if fixtures[:near_miss]
      end

      it "finds the members who used it at generation" do
        expect(described_class.users(check, [user.id, other.id])).to eq(Set[user.id])
      end

      it "agrees at render" do
        expect(used_at_render?(check, user)).to be(true)
        expect(used_at_render?(check, other)).to be(false)
      end
    end
  end

  it "has a fixture for every query check" do
    expect(described_class.query_checks).to match_array(uses.keys)
  end

  it "finds nobody for no members" do
    expect(described_class.users("pens", [])).to eq(Set.new)
  end

  it "rejects an unknown check" do
    expect { described_class.users("teleport", [user.id]) }.to raise_error(ArgumentError)
  end

  describe "attribute checks" do
    it "reads the public name, dashboard and hidden columns from the member" do
      named = build(:user, name: "Moni", preferences: { "dashboard_widgets" => [] })
      plain = build(:user, name: "", preferences: { "collected_inks_table_hidden_fields" => [] })

      expect(described_class.attribute_used?("public_name", named)).to be(true)
      expect(described_class.attribute_used?("public_name", plain)).to be(false)
      expect(described_class.attribute_used?("dashboard", named)).to be(true)
      expect(described_class.attribute_used?("dashboard", plain)).to be(false)
      expect(described_class.attribute_used?("hidden_columns", named)).to be(false)
      expect(described_class.attribute_used?("hidden_columns", plain)).to be(true)
    end
  end
end
