require "rails_helper"

describe YearInReview::Population do
  include YearInReviewHelpers

  let(:window) { YearInReview::Window.new(year: 2026, cutoff_on: Date.new(2026, 11, 13)) }
  let(:full_year) { YearInReview::Window.new(year: 2026, cutoff_on: Date.new(2027, 1, 6)) }

  def eligible(in_window = window, user_ids: nil)
    described_class.new(window: in_window, user_ids:).perform
  end

  describe "events" do
    events = {
      "adding an ink" => ->(user) { add_ink(user) },
      "adding a pen" => ->(user) { add_pen(user) },
      "archiving an ink" => ->(user) { old_ink(user, archived_on: Date.new(2026, 6, 1)) },
      "archiving a pen" => ->(user) { old_pen(user, archived_on: Date.new(2026, 6, 1)) },
      "filling a pen" => ->(user) { fill(user, on: Date.new(2026, 6, 1)) },
      "cleaning a pen" => ->(user) do
        fill(user, on: Date.new(2025, 6, 1), archived_on: Date.new(2026, 6, 1))
      end,
      "using a pen" => ->(user) do
        use(fill(user, on: Date.new(2025, 6, 1)), on: Date.new(2026, 6, 1))
      end,
      "submitting a review" => ->(user) { submit_review(user) },
      "editing an ink page" => ->(user) { edit_catalogue(user) },
      "editing a brand page" => ->(user) { edit_catalogue(user, create(:brand_cluster)) },
      "loving a review" => ->(user) do
        create(:ink_review_love, user:, created_at: Time.utc(2026, 6, 1))
      end,
      "reporting an error" => ->(user) do
        create(:error_report, user:, created_at: Time.utc(2026, 6, 1))
      end,
      "asking the suggester" => ->(user) { run_suggester(user) }
    }

    events.each do |name, action|
      it "makes a member eligible by #{name}" do
        user = member
        instance_exec(user, &action)
        member

        expect(eligible).to eq([user.id])
      end
    end

    it "makes a member eligible by a suggester run in any state but rejected" do
      waiting = member
      approved = member
      rejected = member
      run_suggester(waiting, state: AgentLog::WAITING_FOR_APPROVAL)
      run_suggester(approved, state: AgentLog::APPROVED)
      run_suggester(rejected, state: AgentLog::REJECTED)

      expect(eligible).to contain_exactly(waiting.id, approved.id)
    end

    it "records the dates of each event, and their union per member" do
      user = member
      add_ink(user, at: Time.utc(2026, 3, 1, 12))
      filled = fill(user, on: Date.new(2026, 3, 1))
      use(filled, on: Date.new(2026, 3, 2))

      population = described_class.new(window:)

      expect(population.dates_by_event[:inks_added][user.id]).to eq(Set[Date.new(2026, 3, 1)])
      expect(population.dates_by_event[:usage][user.id]).to eq(Set[Date.new(2026, 3, 2)])
      expect(population.event_dates[user.id]).to eq(Set[Date.new(2026, 3, 1), Date.new(2026, 3, 2)])
    end
  end

  describe "the window" do
    it "ignores dated events before the year, on the cutoff and after it" do
      user = member
      fill(user, on: Date.new(2025, 12, 31))
      fill(user, on: Date.new(2026, 11, 13))
      fill(user, on: Date.new(2026, 12, 24))
      old_ink(user, archived_on: Date.new(2026, 11, 20))
      filled = fill(user, on: Date.new(2025, 12, 1), archived_on: Date.new(2026, 11, 13))
      use(filled, on: Date.new(2025, 12, 31))
      use(filled, on: Date.new(2026, 11, 13))

      expect(eligible).to be_empty
    end

    it "counts future-dated events once the cutoff has passed them" do
      user = member
      fill(user, on: Date.new(2026, 12, 24))

      expect(eligible(full_year)).to eq([user.id])
    end

    it "compares timestamps in UTC whatever the current time zone" do
      before_the_year = member
      last_second = member
      at_cutoff = member
      add_ink(before_the_year, at: Time.utc(2025, 12, 31, 23, 30))
      add_ink(last_second, at: Time.utc(2026, 11, 12, 23, 59, 59))
      add_ink(at_cutoff, at: Time.utc(2026, 11, 13))

      Time.use_zone("Pacific/Auckland") { expect(eligible).to eq([last_second.id]) }
    end

    it "dates timestamped events by their UTC date" do
      user = member
      add_ink(user, at: Time.utc(2026, 3, 1, 23, 30))

      population = described_class.new(window:)

      Time.use_zone("Pacific/Auckland") do
        expect(population.event_dates[user.id]).to eq(Set[Date.new(2026, 3, 1)])
      end
    end
  end

  describe "the base population" do
    it "leaves out spam, bot, unconfirmed and deleting members" do
      excluded = [
        member(spam: true),
        member(bot: true),
        member(confirmed_at: nil),
        member(deletion_requested_at: Time.utc(2026, 10, 1))
      ]
      excluded.each { |user| add_ink(user) }

      expect(eligible).to be_empty
    end

    it "keeps members whose spam or bot flag is NULL" do
      user = member.tap { |record| record.update_columns(spam: nil, bot: nil) }
      add_ink(user)

      expect(eligible).to eq([user.id])
    end

    it "leaves out members who signed up after the year and backdated their activity" do
      joined_on_new_years_eve = member(created_at: Time.utc(2026, 12, 31, 23, 59))
      joined_next_year = member(created_at: Time.utc(2027, 1, 1))
      [joined_on_new_years_eve, joined_next_year].each do |user|
        fill(user, on: Date.new(2026, 6, 1))
      end

      expect(eligible(full_year)).to eq([joined_on_new_years_eve.id])
    end

    it "includes admins for their own activity" do
      admin = member(admin: true)
      fill(admin, on: Date.new(2026, 6, 1))

      expect(eligible).to eq([admin.id])
    end
  end

  describe "system activity" do
    it "does not count automatic review submissions" do
      admin = member(admin: true)
      submit_review(admin, extra_data: { "explanation" => "Found by the review finder" })
      submit_review(admin, extra_data: { "explanation" => nil })

      expect(eligible).to be_empty
    end

    it "does not count an admin's submissions from before the explanation key existed" do
      admin = member(admin: true)
      submit_review(admin, at: Time.utc(2025, 3, 1))
      year_2025 = YearInReview::Window.new(year: 2025, cutoff_on: Date.new(2026, 1, 6))

      expect(eligible(year_2025)).to be_empty

      submit_review(admin, at: Time.utc(2025, 7, 1))

      expect(eligible(year_2025)).to eq([admin.id])
    end

    it "does not count catalogue edits without a whodunnit" do
      edit_catalogue(nil)

      expect(PaperTrail::Version.where(event: "update").count).to eq(1)
      expect(eligible).to be_empty
    end

    it "does not count spam classifier runs, which are owned by users too" do
      user = member
      create(:agent_log, :spam_classifier, owner: user, created_at: Time.utc(2026, 6, 1))

      expect(eligible).to be_empty
    end

    it "does not count suggester runs of admins" do
      admin = member(admin: true)
      run_suggester(admin)

      expect(eligible).to be_empty
    end

    it "does not count suggester runs owned by something other than a user" do
      run_suggester(nil, owner_type: "User", owner_id: nil)
      run_suggester(create(:macro_cluster))

      expect(eligible).to be_empty
    end
  end

  describe "user_ids" do
    it "limits the population to the given members" do
      chosen = member
      other = member
      never_active = member
      [chosen, other].each { |user| add_ink(user) }

      expect(eligible(user_ids: [chosen.id, never_active.id])).to eq([chosen.id])
    end

    it "still applies the base population rules to the given members" do
      spammer = member(spam: true)
      add_ink(spammer)

      expect(eligible(user_ids: [spammer.id])).to be_empty
    end
  end
end
