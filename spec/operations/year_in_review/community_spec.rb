require "rails_helper"

describe YearInReview::Community do
  include YearInReviewHelpers

  let(:window) { YearInReview::Window.new(year: 2026, cutoff_on: Date.new(2026, 11, 13)) }

  before do
    stub_const(
      "YearInReview::Community::THRESHOLDS",
      { named_item: 4, breakout_owners: 3, aggregate: 2, day_level: 5 }
    )
  end

  def community
    described_class.new(window:, activity: YearInReview::Activity.new(window:).perform).perform
  end

  def members(count, **attributes)
    Array.new(count) { member(**attributes) }
  end

  def clustered_ink(user, cluster, at: Time.utc(2019, 1, 1), ignored: false, **attributes)
    add_ink(
      user,
      at:,
      micro_cluster: create(:micro_cluster, macro_cluster: cluster, ignored:),
      **attributes
    )
  end

  def fill_cluster(users, cluster, on: Date.new(2026, 6, 1), **attributes)
    users.map { |user| fill(user, on:, ink: clustered_ink(user, cluster, **attributes)) }
  end

  describe "hero" do
    it "counts the eligible members, all fills and the distinct public inks filled" do
      cluster = create(:macro_cluster)
      other_cluster = create(:macro_cluster)
      private_cluster = create(:macro_cluster)
      fillers = members(2)
      fill_cluster(fillers, cluster)
      fill_cluster(fillers.first(1), other_cluster)
      fill_cluster(fillers, private_cluster, private: true)
      fill(fillers.first, on: Date.new(2026, 6, 2))
      add_ink(member)

      expect(community[:hero]).to eq(active_members: 3, fills: 6, distinct_inks_filled: 2)
    end

    it "leaves out fills and inks when fewer members than the aggregate threshold filled" do
      fill_cluster(members(1), create(:macro_cluster))
      add_ink(member)

      expect(community[:hero]).to eq(active_members: 2)
    end

    it "shows nothing with fewer active members than the aggregate threshold" do
      fill(member, on: Date.new(2026, 6, 1))

      expect(community[:hero]).to eq({})
    end
  end

  describe "year in numbers" do
    it "counts fills and the inks and pens added with the members behind them, private inks included" do
      first, second = members(2)
      fill(first, on: Date.new(2026, 3, 1))
      fill(second, on: Date.new(2026, 3, 2))
      fill(second, on: Date.new(2026, 3, 3))
      add_ink(first, private: true)
      add_ink(second, kind: "sample")
      add_pen(first)
      add_pen(second)

      expect(community[:numbers]).to eq(
        fills: {
          count: 3,
          members: 2
        },
        inks_added: {
          count: 2,
          members: 2
        },
        pens_added: {
          count: 2,
          members: 2
        }
      )
    end
  end

  describe "breakout inks" do
    def new_ink(owners, cluster, at: Time.utc(2026, 5, 1), **attributes)
      owners.each { |owner| clustered_ink(owner, cluster, at:, **attributes) }
    end

    it "lists inks first added in the window with their public owners up to the cutoff" do
      breakout = create(:macro_cluster, color: "#957e73")
      quiet = create(:macro_cluster)
      known = create(:macro_cluster)
      new_ink(members(3), breakout, at: Time.utc(2026, 4, 10))
      new_ink(members(1), breakout, private: true)
      new_ink(members(1), breakout, at: Time.utc(2026, 11, 13))
      new_ink(members(1, deletion_requested_at: Time.utc(2026, 10, 1)), breakout)
      new_ink(members(2), quiet)
      new_ink(members(5), known, at: Time.utc(2025, 12, 31))
      new_ink(members(3), known)

      expect(community[:breakout_inks]).to eq(
        [
          {
            name: breakout.name,
            hex: "#957e73",
            macro_cluster_id: breakout.id,
            owners: 3,
            first_added_on: Date.new(2026, 4, 10)
          }
        ]
      )
    end

    it "counts an ink as new while fewer members than the limit added it before, private ones included, spam left out" do
      stub_const("YearInReview::Community::EARLIER_MEMBERS_OF_NEW_INK", 2)
      stray = create(:macro_cluster)
      new_ink(members(1), stray, at: Time.utc(2023, 4, 9), private: true)
      new_ink(members(3), stray, at: Time.utc(2026, 3, 4))
      known = create(:macro_cluster)
      new_ink(members(1), known, at: Time.utc(2025, 6, 1))
      new_ink(members(1), known, at: Time.utc(2025, 6, 1), private: true)
      new_ink(members(3), known)
      spammed = create(:macro_cluster)
      new_ink(members(2, spam: true), spammed, at: Time.utc(2025, 6, 1))
      new_ink(members(3), spammed)

      breakout = community[:breakout_inks]

      expect(breakout.map { |ink| ink[:macro_cluster_id] }).to contain_exactly(stray.id, spammed.id)
      expect(breakout.find { |ink| ink[:macro_cluster_id] == stray.id }).to include(
        owners: 3,
        first_added_on: Date.new(2026, 3, 4)
      )
    end

    it "folds three or more inks of one release line into one entry" do
      line =
        %w[#11 #12 #13].map.with_index do |number, index|
          create(
            :macro_cluster,
            brand_name: "Diamine",
            line_name: "Inkvent 2026 #{number}",
            ink_name: "Ink #{index}",
            color: "#00000#{index}"
          )
        end
      pair = Array.new(2) { create(:macro_cluster, brand_name: "Lamy", line_name: "Special") }
      new_ink(members(5), line[0], at: Time.utc(2026, 9, 26))
      new_ink(members(4), line[1], at: Time.utc(2026, 9, 25))
      new_ink(members(3), line[2], at: Time.utc(2026, 9, 27))
      pair.each { |cluster| new_ink(members(3), cluster) }

      breakout = community[:breakout_inks]

      expect(breakout.first).to eq(
        release_line: "Diamine Inkvent 2026",
        ink_count: 3,
        owners: 5,
        median_owners: 4,
        hexes: %w[#000000 #000001 #000002],
        first_added_on: Date.new(2026, 9, 25)
      )
      expect(breakout.drop(1).map { |ink| ink[:macro_cluster_id] }).to match_array(pair.map(&:id))
    end
  end

  describe "most added inks" do
    def add_to(owners, cluster, at: Time.utc(2026, 5, 1), **attributes)
      owners.each { |owner| clustered_ink(owner, cluster, at:, **attributes) }
    end

    it "ranks public inks, new ones included, by the members who added them in the window" do
      popular = create(:macro_cluster, color: "#9a1c76")
      fresh = create(:macro_cluster)
      add_to(members(1), popular, at: Time.utc(2019, 1, 1))
      twice = members(5)
      add_to(twice, popular)
      add_to(twice.first(1), popular, at: Time.utc(2026, 6, 1))
      add_to(members(4), fresh)
      add_to(members(1), fresh, at: Time.utc(2026, 11, 13))
      add_to(members(3, spam: true), fresh)
      add_to(members(3), fresh, private: true)

      expect(community[:most_added_inks]).to eq(
        [
          { name: popular.name, hex: "#9a1c76", macro_cluster_id: popular.id, members: 5 },
          { name: fresh.name, hex: fresh.color, macro_cluster_id: fresh.id, members: 4 }
        ]
      )
    end
  end

  describe "rising inks" do
    def add_to(owners, cluster, at: Time.utc(2026, 5, 1), **attributes)
      owners.each { |owner| clustered_ink(owner, cluster, at:, **attributes) }
    end

    def known(cluster)
      cluster.tap { add_to(members(5), _1, at: Time.utc(2019, 1, 1)) }
    end

    it "ranks known inks by how many more members added them than in the same part of the year before, then by members" do
      riser = known(create(:macro_cluster, color: "#4f2799"))
      steady = known(create(:macro_cluster))
      climber = known(create(:macro_cluster))
      add_to(members(5), riser)
      add_to(members(1), riser, at: Time.utc(2025, 6, 1))
      add_to(members(1), riser, at: Time.utc(2025, 11, 13))
      add_to(members(6), steady)
      add_to(members(6), steady, at: Time.utc(2025, 6, 1))
      add_to(members(4), climber)

      expect(community[:rising_inks]).to eq(
        [
          {
            name: riser.name,
            hex: "#4f2799",
            macro_cluster_id: riser.id,
            members: 5,
            previous_members: 1
          },
          {
            name: climber.name,
            hex: climber.color,
            macro_cluster_id: climber.id,
            members: 4,
            previous_members: 0
          }
        ]
      )
    end

    it "leaves out new inks, inks too few members added and private additions" do
      add_to(members(5), create(:macro_cluster))
      rare = known(create(:macro_cluster))
      add_to(members(3), rare)
      add_to(members(2), rare, private: true)

      expect(community[:rising_inks]).to eq([])
    end
  end

  describe "colours" do
    it "shares public fills out by colour family, from the ink's colour or its cluster's" do
      blue = create(:macro_cluster)
      fillers = members(2)
      fill_cluster(fillers, blue, color: "#1b75d9")
      fill_cluster(fillers, blue, color: "", cluster_color: "#1f5684")
      fill_cluster(fillers.first(1), create(:macro_cluster), color: "#9a1c76")
      fill_cluster(fillers, create(:macro_cluster), color: "#9a1c76", private: true)
      fill_cluster(fillers, create(:macro_cluster), color: "")

      expect(community[:colours][:families]).to eq(
        [{ family: "blue", share: 0.8, fills: 4, members: 2 }]
      )
    end

    it "leaves out fills of inks in an ignored micro cluster or in none" do
      fillers = members(2)
      fill_cluster(fillers, create(:macro_cluster), color: "#1b75d9")
      fill_cluster(fillers, create(:macro_cluster), color: "#9a1c76", ignored: true)
      fillers.each do |user|
        fill(user, on: Date.new(2026, 6, 1), ink: old_ink(user, color: "#d91b1b"))
      end

      expect(community[:colours][:families]).to eq(
        [{ family: "blue", share: 1.0, fills: 2, members: 2 }]
      )
    end
  end

  describe "built by the community" do
    it "counts what people did, without the system's work" do
      reviewers = members(2)
      admin = member(admin: true)
      reviewers.each do |reviewer|
        submit_review(reviewer, review: create(:ink_review, approved_at: Time.utc(2026, 6, 2)))
      end
      submit_review(admin, extra_data: { "explanation" => "Found by the agent" })
      editors = members(2)
      editors.each { |editor| edit_catalogue(editor) }
      edit_catalogue(nil)
      editors.each do |editor|
        create(:ink_review_love, user: editor, created_at: Time.utc(2026, 6, 3))
      end
      first_inks =
        members(2).map do |user|
          clustered_ink(user, create(:macro_cluster), at: Time.utc(2026, 2, 1))
        end

      built = community[:built_by_the_community]

      expect(built).not_to include(:review_submissions)
      expect(built).to include(
        approved_reviews: {
          count: 2,
          members: 2
        },
        first_reviews_of_an_ink: {
          count: 2,
          members: 2
        },
        first_on_fpc: {
          count: first_inks.size,
          members: 2
        },
        loves_given: {
          count: 2,
          members: 2
        },
        contributors: {
          count: 4,
          members: 4
        }
      )
      expect(built[:catalogue_edits]).to eq(
        "all" => {
          "versions" => 2,
          "editors" => 2,
          "items" => 2
        },
        "ink_descriptions" => {
          "versions" => 2,
          "editors" => 2,
          "items" => 2
        },
        "first_ink_descriptions" => {
          "versions" => 2,
          "editors" => 2,
          "items" => 2
        }
      )
    end

    it "counts each member who submitted a review, edited the catalogue, loved a review or reported a problem once" do
      reviewer, editor, lover, reporter = members(4)
      submit_review(reviewer)
      edit_catalogue(reviewer)
      edit_catalogue(editor, create(:macro_cluster, description: "Old"), description: "")
      create(:ink_review_love, user: lover, created_at: Time.utc(2026, 6, 3))
      create(:error_report, user: reporter, created_at: Time.utc(2026, 6, 3))
      first_on_fpc = member
      clustered_ink(first_on_fpc, create(:macro_cluster), at: Time.utc(2026, 2, 1))
      run_suggester(member)

      expect(community[:built_by_the_community][:contributors]).to eq(count: 4, members: 4)
    end

    it "hides every contribution with fewer members behind it than the aggregate threshold" do
      reviewer = member
      submit_review(reviewer, review: create(:ink_review, approved_at: Time.utc(2026, 6, 2)))
      edit_catalogue(reviewer)
      create(:error_report, user: reviewer, created_at: Time.utc(2026, 6, 3))

      expect(community[:built_by_the_community]).to eq({})
    end

    it "names no contributor" do
      contributors = members(2, name: "Contributor Name")
      contributors.each do |contributor|
        submit_review(contributor, review: create(:ink_review, approved_at: Time.utc(2026, 6, 2)))
        edit_catalogue(contributor)
      end

      result = community

      expect(result[:built_by_the_community]).to include(:approved_reviews, :catalogue_edits)
      expect(result.to_json).not_to include("Contributor")
    end
  end

  describe "privacy" do
    it "never names nor colours a private ink, however popular" do
      secret =
        create(:macro_cluster, brand_name: "Secretbrand", ink_name: "Hushhush", color: "#abcdef")
      secret.update!(brand_cluster: create(:brand_cluster, name: "Secretbrand"))
      fill_cluster(
        members(8),
        secret,
        at: Time.utc(2026, 5, 1),
        private: true,
        color: "#abcdef",
        brand_name: "Secretbrand",
        ink_name: "Hushhush"
      )
      fill_cluster(members(2), create(:macro_cluster))

      json = community.to_json

      expect(json).not_to include("Secretbrand")
      expect(json).not_to include("Hushhush")
      expect(json).not_to include("abcdef")
    end
  end
end
