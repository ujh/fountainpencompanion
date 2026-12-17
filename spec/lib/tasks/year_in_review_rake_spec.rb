require "rails_helper"
require "rake"

describe "year_in_review rake tasks" do
  include ActiveSupport::Testing::TimeHelpers

  before(:all) do
    Rake.application = Rake::Application.new
    Rake.application.rake_require("tasks/year_in_review", [Rails.root.join("lib").to_s], [])
    Rake::Task.define_task(:environment)
  end

  after(:all) { Rake.application = Rake::Application.new }

  def run_task(name, **env)
    task = Rake::Task["year_in_review:#{name}"]
    task.reenable
    with_env(env) { capture_stdout { task.invoke } }
  end

  def with_env(env)
    previous = ENV.to_h.slice("YEAR", "CUTOFF_ON")
    ENV.delete("YEAR")
    ENV.delete("CUTOFF_ON")
    env.each { |key, value| ENV[key.to_s] = value }
    yield
  ensure
    ENV.delete("YEAR")
    ENV.delete("CUTOFF_ON")
    ENV.update(previous)
  end

  def capture_stdout
    original = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  ensure
    $stdout = original
  end

  def expect_abort(name, message, **env)
    task = Rake::Task["year_in_review:#{name}"]
    task.reenable
    with_env(env) do
      expect { task.invoke }.to raise_error(SystemExit).and output(/#{message}/).to_stderr
    end
  end

  describe "year_in_review:generate" do
    it "enqueues the generation of the year" do
      run_task(:generate, YEAR: "2026")

      expect(GenerateYearInReviews.jobs.map { |job| job["args"] }).to eq([[2026, nil]])
    end

    it "passes a cutoff on" do
      run_task(:generate, YEAR: "2026", CUTOFF_ON: "2026-11-13")

      expect(GenerateYearInReviews.jobs.map { |job| job["args"] }).to eq([[2026, "2026-11-13"]])
    end

    it "passes the cutoff on in ISO 8601" do
      run_task(:generate, YEAR: "2026", CUTOFF_ON: "20261113")

      expect(GenerateYearInReviews.jobs.map { |job| job["args"] }).to eq([[2026, "2026-11-13"]])
    end

    it "needs a valid cutoff on" do
      expect_abort(:generate, "CUTOFF_ON must be a date", YEAR: "2026", CUTOFF_ON: "2026-13-01")
      expect_abort(:generate, "CUTOFF_ON must be a date", YEAR: "2026", CUTOFF_ON: "yesterday")
      expect(GenerateYearInReviews.jobs).to be_empty
    end

    it "needs a year" do
      expect_abort(:generate, "Set YEAR")
      expect_abort(:generate, "YEAR must be a year", YEAR: "last")
      expect(GenerateYearInReviews.jobs).to be_empty
    end
  end

  describe "year_in_review:release" do
    it "releases the year's cohort now and leaves other years alone" do
      cohort = create(:year_in_review_cohort, year: 2026)
      other = create(:year_in_review_cohort, year: 2025)

      travel_to(Time.utc(2027, 1, 6, 9)) { run_task(:release, YEAR: "2026") }

      expect(cohort.reload.released_at).to eq(Time.utc(2027, 1, 6, 9))
      expect(other.reload).not_to be_released
    end

    it "fails without a cohort for the year" do
      create(:year_in_review_cohort, year: 2025)

      expect_abort(:release, "No Year in Review cohort for 2026", YEAR: "2026")
      expect(YearInReviewCohort.released).to be_empty
    end
  end

  describe "year_in_review:unrelease" do
    it "hides the year's cohort again" do
      cohort = create(:year_in_review_cohort, :released, year: 2026)
      other = create(:year_in_review_cohort, :released, year: 2025)

      run_task(:unrelease, YEAR: "2026")

      expect(cohort.reload).not_to be_released
      expect(other.reload).to be_released
    end

    it "fails without a cohort for the year" do
      expect_abort(:unrelease, "No Year in Review cohort for 2026", YEAR: "2026")
    end
  end

  describe "year_in_review:status" do
    it "shows the cohort, its release and the stored recaps by profile" do
      cohort =
        create(
          :year_in_review_cohort,
          year: 2026,
          generated_at: Time.utc(2027, 1, 5, 10),
          cutoff_on: Date.new(2027, 1, 1),
          user_count: 3
        )
      create(:year_in_review, cohort:, profile: "P1")
      create(:year_in_review, cohort:, profile: "P1", published_at: Time.utc(2027, 1, 6))
      create(:year_in_review, cohort:, profile: "welcome")
      create(:year_in_review, profile: "P2")

      output = run_task(:status, YEAR: "2026")

      expect(output).to eq(<<~TEXT)
        Year:         2026
        Generated at: 2027-01-05T10:00:00Z
        Cutoff on:    2027-01-01
        Released:     no
        Eligible:     3
        Recaps:       3
        Shared:       1
          P1: 2
          welcome: 1
      TEXT

      cohort.update!(released_at: Time.utc(2027, 1, 6, 9))
      expect(run_task(:status, YEAR: "2026")).to include("Released:     2027-01-06T09:00:00Z")
    end

    it "fails without a cohort for the year" do
      expect_abort(:status, "No Year in Review cohort for 2026", YEAR: "2026")
    end
  end
end
