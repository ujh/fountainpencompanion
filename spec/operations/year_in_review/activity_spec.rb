require "rails_helper"

describe YearInReview::Activity do
  include YearInReviewHelpers

  let(:window) { YearInReview::Window.new(year: 2026, cutoff_on: Date.new(2026, 11, 13)) }
  let(:user) { member }

  def activity(user_ids: nil)
    described_class.new(window:, user_ids:).perform
  end

  def row_for(member)
    activity.fetch(member.id)
  end

  def clustered_ink(user, cluster, at: Time.utc(2026, 6, 1), ignored: false, **attributes)
    micro_cluster = create(:micro_cluster, macro_cluster: cluster, ignored:)
    add_ink(user, at:, micro_cluster:, **attributes)
  end

  it "returns one row per eligible member, keyed by user id" do
    active = member
    inactive = member
    spammer = member(spam: true)
    add_ink(active)
    add_ink(inactive, at: Time.utc(2025, 6, 1))
    add_ink(spammer)

    expect(activity.keys).to eq([active.id])
  end

  describe "membership" do
    it "tells existing members from members who joined during the year, in UTC" do
      existing = member(created_at: Time.utc(2025, 12, 31, 23, 30))
      joined = member(created_at: Time.utc(2026, 1, 1))
      [existing, joined].each { |user| add_ink(user) }

      rows = Time.use_zone("Pacific/Auckland") { activity }

      expect(rows[existing.id]).to include(member_since: Date.new(2025, 12, 31), new_member: false)
      expect(rows[joined.id]).to include(member_since: Date.new(2026, 1, 1), new_member: true)
    end
  end

  describe "active days" do
    it "counts the distinct dates of every kind of event, by month" do
      add_ink(user, at: Time.utc(2026, 3, 1, 8))
      filled = fill(user, on: Date.new(2026, 3, 1), archived_on: Date.new(2026, 6, 2))
      use(filled, on: Date.new(2026, 3, 2))
      old_pen(user, archived_on: Date.new(2026, 6, 1))
      submit_review(user, at: Time.utc(2026, 4, 1))
      edit_catalogue(user, at: Time.utc(2026, 4, 1, 12))
      create(:ink_review_love, user:, created_at: Time.utc(2026, 5, 1))
      create(:error_report, user:, created_at: Time.utc(2026, 5, 2))
      run_suggester(user, at: Time.utc(2026, 5, 3))

      expect(row_for(user)).to include(
        active_days: 8,
        active_days_by_month: [0, 0, 2, 1, 3, 2, 0, 0, 0, 0, 0, 0]
      )
    end

    it "leaves out system activity" do
      admin = member(admin: true)
      fill(admin, on: Date.new(2026, 3, 1))
      submit_review(admin, at: Time.utc(2026, 4, 1), extra_data: { "explanation" => "Agent" })
      run_suggester(admin, at: Time.utc(2026, 5, 1))
      create(:agent_log, :spam_classifier, owner: admin, created_at: Time.utc(2026, 5, 2))

      expect(row_for(admin)).to include(
        active_days: 1,
        reviews: include(submitted: 0),
        suggester_runs: 0
      )
    end
  end

  describe "fills" do
    it "counts fills, refills, unique pairs and the distinct inks and pens filled" do
      cluster = create(:macro_cluster)
      bottle = clustered_ink(user, cluster, at: Time.utc(2019))
      sample = clustered_ink(user, cluster, at: Time.utc(2019))
      unclustered = old_ink(user)
      ignored = clustered_ink(user, cluster, at: Time.utc(2019), ignored: true)
      pen = old_pen(user)
      other_pen = old_pen(user)

      fill(user, ink: bottle, pen:, on: Date.new(2025, 12, 1))
      fill(user, ink: bottle, pen:, on: Date.new(2026, 2, 1))
      fill(user, ink: sample, pen: other_pen, on: Date.new(2026, 3, 1))
      fill(user, ink: sample, pen: other_pen, on: Date.new(2026, 3, 1))
      fill(user, ink: unclustered, pen:, on: Date.new(2026, 4, 1))
      fill(user, ink: ignored, pen: other_pen, on: Date.new(2026, 5, 1))
      fill(user, ink: bottle, pen:, on: Date.new(2026, 11, 20))

      expect(row_for(user)).to include(
        fills: 5,
        refills: 2,
        unique_pairs: 4,
        distinct_inks_filled: 3,
        distinct_pens_filled: 2
      )
    end

    it "has zeros for members who did not fill a pen" do
      add_ink(user)

      expect(row_for(user)).to include(
        fills: 0,
        refills: 0,
        unique_pairs: 0,
        distinct_inks_filled: 0,
        distinct_pens_filled: 0,
        top_pairing: nil
      )
    end
  end

  describe "usage" do
    it "counts usage records, usage days and the longest streak inside the window" do
      first = fill(user, on: Date.new(2025, 12, 1))
      second = fill(user, on: Date.new(2025, 12, 1))
      use(first, on: Date.new(2025, 12, 31))
      [1, 2, 4, 5, 6].each { |day| use(first, on: Date.new(2026, 1, day)) }
      use(second, on: Date.new(2026, 1, 2))
      [12, 13, 14, 15].each { |day| use(second, on: Date.new(2026, 11, day)) }

      expect(row_for(user)).to include(usage_records: 7, usage_days: 6, longest_usage_streak: 3)
    end

    it "finds the pen and ink used on the most days, with the ink's private flag" do
      ink = old_ink(user, private: true)
      pen = old_pen(user)
      favourite =
        fill(user, ink:, pen:, on: Date.new(2025, 12, 1), archived_on: Date.new(2026, 2, 1))
      refilled = fill(user, ink:, pen:, on: Date.new(2026, 2, 1))
      other = fill(user, on: Date.new(2026, 1, 1))
      use(favourite, on: Date.new(2026, 1, 1))
      use(refilled, on: Date.new(2026, 2, 2))
      use(refilled, on: Date.new(2026, 2, 3))
      [1, 2].each { |day| use(other, on: Date.new(2026, 1, day + 1)) }
      busy_ink = old_ink(user)
      busy_pen = old_pen(user)
      2.times do
        twin = fill(user, ink: busy_ink, pen: busy_pen, on: Date.new(2026, 1, 1))
        [5, 6].each { |day| use(twin, on: Date.new(2026, 1, day)) }
      end

      expect(row_for(user)[:top_pairing]).to eq(
        collected_ink_id: ink.id,
        collected_pen_id: pen.id,
        ink_private: true,
        days: 3
      )
    end

    it "breaks ties between pairings by the lowest ink id" do
      first = fill(user, on: Date.new(2026, 1, 1))
      second = fill(user, on: Date.new(2026, 1, 1))
      use(second, on: Date.new(2026, 1, 1))
      use(first, on: Date.new(2026, 1, 1))

      expect(row_for(user)[:top_pairing]).to include(collected_ink_id: first.collected_ink_id)
    end

    it "breaks ties between pairings of the same ink by the lowest pen id" do
      ink = old_ink(user)
      first_pen = old_pen(user)
      second_pen = old_pen(user)
      second = fill(user, ink:, pen: second_pen, on: Date.new(2026, 1, 1))
      first = fill(user, ink:, pen: first_pen, on: Date.new(2026, 1, 1))
      use(second, on: Date.new(2026, 1, 1))
      use(first, on: Date.new(2026, 1, 1))

      expect(row_for(user)[:top_pairing]).to eq(
        collected_ink_id: ink.id,
        collected_pen_id: first_pen.id,
        ink_private: false,
        days: 1
      )
    end
  end

  describe "collection changes" do
    it "counts inks by kind and pens added, archived and cleaned in the window" do
      add_ink(user, kind: "bottle")
      add_ink(user, kind: "bottle")
      add_ink(user, kind: "sample")
      add_ink(user, kind: "")
      add_ink(user, kind: nil)
      add_ink(user, kind: "bottle", at: Time.utc(2026, 11, 13))
      add_pen(user)
      add_pen(user, at: Time.utc(2025, 12, 31, 23, 59))
      old_ink(user, kind: "sample", archived_on: Date.new(2026, 5, 1))
      old_ink(user, kind: "sample", archived_on: Date.new(2026, 11, 13))
      old_pen(user, archived_on: Date.new(2026, 5, 1))
      fill(user, on: Date.new(2025, 12, 1), archived_on: Date.new(2026, 1, 1))
      fill(user, on: Date.new(2025, 12, 1), archived_on: Date.new(2025, 12, 31))

      expect(row_for(user)).to include(
        inks_added: {
          "bottle" => 2,
          "sample" => 1,
          "other" => 2
        },
        pens_added: 1,
        inks_archived: {
          "sample" => 1
        },
        pens_archived: 1,
        pens_cleaned: 1
      )
    end

    it "does not count a pen as cleaned when the same ink went back into it that day" do
      ink = old_ink(user)
      pen = old_pen(user)
      fill(user, ink:, pen:, on: Date.new(2026, 1, 1), archived_on: Date.new(2026, 2, 1))
      fill(user, ink:, pen:, on: Date.new(2026, 2, 1), archived_on: Date.new(2026, 3, 1))
      fill(user, ink:, pen:, on: Date.new(2026, 3, 2), archived_on: Date.new(2026, 4, 1))
      fill(user, ink: old_ink(user), pen:, on: Date.new(2026, 4, 1))
      fill(user, ink:, pen:, on: Date.new(2026, 5, 1), archived_on: Date.new(2026, 6, 1))
      fill(user, ink:, pen: old_pen(user), on: Date.new(2026, 6, 1))

      expect(row_for(user)).to include(fills: 6, pens_cleaned: 3)
    end
  end

  describe "reviews" do
    let(:cluster) { create(:macro_cluster) }
    let(:old_time) { Time.utc(2026, 1, 1) }

    def approved_review(cluster: self.cluster, at: Time.utc(2026, 6, 1))
      create(:ink_review, macro_cluster: cluster, approved_at: at, created_at: at)
    end

    it "counts submissions by people and the approved reviews they submitted first" do
      first_in_cluster = approved_review
      second_in_cluster = approved_review(at: Time.utc(2026, 7, 1))
      queued = create(:ink_review, macro_cluster: cluster)
      rejected = create(:ink_review, macro_cluster: cluster, rejected_at: Time.utc(2026, 6, 2))
      submit_review(user, review: first_in_cluster)
      submit_review(user, review: second_in_cluster)
      submit_review(user, review: queued)
      submit_review(user, review: rejected)
      submit_review(user, extra_data: { "explanation" => "Found by the review finder" })

      expect(row_for(user)[:reviews]).to include(
        submitted: 4,
        added: 2,
        inks: 1,
        first_review_inks: 1
      )
    end

    it "does not count a review that someone else submitted first" do
      review = approved_review
      submit_review(
        member(admin: true),
        review:,
        at: Time.utc(2026, 5, 1),
        extra_data: {
          "explanation" => nil
        }
      )
      submit_review(user, review:, at: Time.utc(2026, 5, 2))

      expect(row_for(user)[:reviews]).to include(submitted: 1, added: 0)
    end

    it "does not count a review the member first submitted before the year" do
      review = approved_review
      submit_review(user, review:, at: Time.utc(2025, 12, 31, 23, 59))
      submit_review(user, review:, at: Time.utc(2026, 5, 2), url: "https://example.com/again")

      expect(row_for(user)[:reviews]).to include(submitted: 1, added: 0)
    end

    it "counts the first review of an ink only when no approved review is older" do
      approved_review(at: Time.utc(2025, 1, 1))
      later = approved_review
      unreviewed_cluster = create(:macro_cluster)
      create(:ink_review, macro_cluster: unreviewed_cluster, created_at: Time.utc(2025, 1, 1))
      first = approved_review(cluster: unreviewed_cluster)
      submit_review(user, review: later)
      submit_review(user, review: first)

      expect(row_for(user)[:reviews]).to include(added: 2, inks: 2, first_review_inks: 1)
    end

    it "counts loves on those reviews from other members during the window" do
      review = approved_review
      not_first = approved_review
      submit_review(member, review: not_first, at: Time.utc(2026, 5, 1))
      submit_review(user, review:)
      submit_review(user, review: not_first)
      create(:ink_review_love, ink_review: review, user: member, created_at: Time.utc(2026, 7, 1))
      create(:ink_review_love, ink_review: review, user: member, created_at: Time.utc(2026, 7, 2))
      create(:ink_review_love, ink_review: review, user:, created_at: Time.utc(2026, 7, 1))
      create(
        :ink_review_love,
        ink_review: review,
        user: member(spam: true),
        created_at: Time.utc(2026, 7, 1)
      )
      create(:ink_review_love, ink_review: review, user: member, created_at: Time.utc(2026, 11, 13))
      create(:ink_review_love, ink_review: not_first, user: member, created_at: old_time)

      expect(row_for(user)[:reviews]).to include(loves_received: 2)
      expect(row_for(user)[:loves_given]).to eq(1)
    end
  end

  describe "catalogue edits" do
    it "counts edited items per category, without removed descriptions" do
      described = create(:macro_cluster, description: "Old")
      emptied = create(:macro_cluster, description: "Old")
      edit_catalogue(user, described, description: "New")
      edit_catalogue(user, emptied, description: "")
      edit_catalogue(user, create(:macro_cluster), manual_ink_name: "Fixed")
      edit_catalogue(user, create(:brand_cluster), description: "Brand")
      edit_catalogue(nil, create(:macro_cluster), description: "System")

      expect(row_for(user)[:catalogue_edits]).to eq(
        "all" => 4,
        "ink_descriptions" => 1,
        "first_ink_descriptions" => 0,
        "brand_descriptions" => 1,
        "first_brand_descriptions" => 1,
        "name_fixes" => 1,
        "colour_cleanups" => 0
      )
    end

    it "has zeros for members who did not edit" do
      add_ink(user)

      expect(row_for(user)[:catalogue_edits]).to eq(YearInReview::HumanEdits::KEYS.index_with(0))
    end
  end

  describe "loves, error reports and suggester runs" do
    it "counts them inside the window" do
      create(:ink_review_love, user:, created_at: Time.utc(2026, 5, 1))
      create(:ink_review_love, user:, created_at: Time.utc(2026, 11, 13))
      create(:error_report, user:, created_at: Time.utc(2026, 5, 1))
      run_suggester(user)
      run_suggester(user, state: AgentLog::APPROVED)
      run_suggester(user, state: AgentLog::REJECTED)
      create(:agent_log, :spam_classifier, owner: user, created_at: Time.utc(2026, 6, 1))

      expect(row_for(user)).to include(loves_given: 1, error_reports: 1, suggester_runs: 2)
    end
  end

  describe "first on FPC" do
    let(:cluster) { create(:macro_cluster) }

    it "lists the inks the member was first to add, with the members who added them since" do
      first = clustered_ink(user, cluster, at: Time.utc(2026, 3, 1), private: true)
      clustered_ink(user, cluster, at: Time.utc(2026, 3, 2))
      clustered_ink(member, cluster, at: Time.utc(2026, 4, 1))
      clustered_ink(member, cluster, at: Time.utc(2026, 4, 2))
      clustered_ink(member(spam: true), cluster, at: Time.utc(2026, 4, 3))
      clustered_ink(member, cluster, at: Time.utc(2026, 11, 13))

      expect(row_for(user)[:first_on_fpc]).to eq(
        inks: [
          {
            collected_ink_id: first.id,
            macro_cluster_id: cluster.id,
            private: true,
            members_since: 2
          }
        ],
        members_since: 2
      )
    end

    it "counts each later member once across all first inks" do
      other_cluster = create(:macro_cluster)
      clustered_ink(user, cluster, at: Time.utc(2026, 3, 1))
      clustered_ink(user, other_cluster, at: Time.utc(2026, 3, 1))
      follower = member
      clustered_ink(follower, cluster, at: Time.utc(2026, 4, 1))
      clustered_ink(follower, other_cluster, at: Time.utc(2026, 4, 1))

      first_on_fpc = row_for(user)[:first_on_fpc]

      expect(first_on_fpc[:inks].map { |ink| ink[:members_since] }).to eq([1, 1])
      expect(first_on_fpc[:members_since]).to eq(1)
    end

    it "does not count an ink that another member added earlier, even last year" do
      clustered_ink(member, cluster, at: Time.utc(2025, 3, 1))
      clustered_ink(user, cluster, at: Time.utc(2026, 3, 1))

      expect(row_for(user)[:first_on_fpc]).to eq(inks: [], members_since: 0)
    end

    it "ignores earlier inks of spam members and of ignored micro clusters" do
      clustered_ink(member(spam: true), cluster, at: Time.utc(2026, 1, 1))
      clustered_ink(member, cluster, at: Time.utc(2026, 1, 2), ignored: true)
      first = clustered_ink(user, cluster, at: Time.utc(2026, 3, 1))

      expect(row_for(user)[:first_on_fpc][:inks].map { |ink| ink[:collected_ink_id] }).to eq(
        [first.id]
      )
    end

    it "does not count inks without a macro cluster, in ignored micro clusters or added before the year" do
      add_ink(user, micro_cluster: create(:micro_cluster))
      clustered_ink(user, cluster, ignored: true)
      clustered_ink(user, create(:macro_cluster), at: Time.utc(2025, 12, 31, 23, 59))

      expect(row_for(user)[:first_on_fpc][:inks]).to be_empty
    end
  end

  describe "user_ids" do
    let(:other) { member }
    let(:taken_cluster) { create(:macro_cluster) }
    let(:own_cluster) { create(:macro_cluster) }

    before do
      clustered_ink(other, taken_cluster, at: Time.utc(2026, 2, 1))
      clustered_ink(user, taken_cluster, at: Time.utc(2026, 5, 1))
      clustered_ink(user, own_cluster, at: Time.utc(2026, 3, 1))
      clustered_ink(other, own_cluster, at: Time.utc(2026, 6, 1))

      contested =
        create(:ink_review, macro_cluster: taken_cluster, approved_at: Time.utc(2026, 4, 1))
      submit_review(other, review: contested, at: Time.utc(2026, 4, 1))
      submit_review(user, review: contested, at: Time.utc(2026, 4, 2))
      own = create(:ink_review, macro_cluster: own_cluster, approved_at: Time.utc(2026, 4, 3))
      submit_review(user, review: own, at: Time.utc(2026, 4, 3))
      create(:ink_review_love, ink_review: own, user:, created_at: Time.utc(2026, 5, 1))
      create(:ink_review_love, ink_review: own, user: other, created_at: Time.utc(2026, 5, 1))

      fill(user, on: Date.new(2026, 5, 1))
      edit_catalogue(user, own_cluster, description: "Text")
      run_suggester(other)
    end

    it "gives each member the same row as the run for everyone" do
      everyone = activity

      expect(activity(user_ids: [user.id])).to eq(user.id => everyone.fetch(user.id))
      expect(activity(user_ids: [other.id])).to eq(other.id => everyone.fetch(other.id))
    end

    it "keeps the rules that compare members when scoped to one" do
      row = activity(user_ids: [user.id]).fetch(user.id)

      expect(row[:first_on_fpc]).to include(members_since: 1)
      expect(row[:first_on_fpc][:inks].map { |ink| ink[:macro_cluster_id] }).to eq([own_cluster.id])
      expect(row[:reviews]).to include(submitted: 2, added: 1, loves_received: 1)
    end

    it "returns nothing for members who are not eligible" do
      expect(activity(user_ids: [member.id])).to be_empty
    end
  end
end
