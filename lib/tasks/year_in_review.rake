namespace :year_in_review do
  year_from_env =
    lambda do
      Integer(ENV.fetch("YEAR") { abort "Set YEAR, e.g. YEAR=2026" }, 10)
    rescue ArgumentError
      abort "YEAR must be a year, e.g. YEAR=2026"
    end

  cutoff_on_from_env =
    lambda do
      cutoff_on = ENV["CUTOFF_ON"].presence
      Date.iso8601(cutoff_on).iso8601 if cutoff_on
    rescue Date::Error
      abort "CUTOFF_ON must be a date, e.g. CUTOFF_ON=2026-12-31"
    end

  cohort_from_env =
    lambda do
      year = year_from_env.call
      YearInReviewCohort.find_by(year:) ||
        abort("No Year in Review cohort for #{year}; run year_in_review:generate first")
    end

  desc "Enqueue the generation of the Year in Review of YEAR (optional CUTOFF_ON=YYYY-MM-DD)"
  task generate: :environment do
    year = year_from_env.call
    cutoff_on = cutoff_on_from_env.call
    GenerateYearInReviews.perform_async(year, cutoff_on)
    puts "Enqueued the Year in Review generation for #{year}"
  end

  desc "Release the Year in Review of YEAR to members"
  task release: :environment do
    cohort = cohort_from_env.call
    cohort.update!(released_at: Time.now.utc)
    puts "Released the Year in Review #{cohort.year} at #{cohort.released_at.utc.iso8601}"
  end

  desc "Hide the Year in Review of YEAR from members again"
  task unrelease: :environment do
    cohort = cohort_from_env.call
    cohort.update!(released_at: nil)
    puts "Unreleased the Year in Review #{cohort.year}"
  end

  desc "Show the state of the Year in Review of YEAR"
  task status: :environment do
    cohort = cohort_from_env.call
    recaps = cohort.year_in_reviews
    puts "Year:         #{cohort.year}"
    puts "Generated at: #{cohort.generated_at.utc.iso8601}"
    puts "Cutoff on:    #{cohort.cutoff_on.iso8601}"
    puts "Released:     #{cohort.released? ? cohort.released_at.utc.iso8601 : "no"}"
    puts "Eligible:     #{cohort.user_count}"
    puts "Recaps:       #{recaps.count}"
    puts "Shared:       #{recaps.where.not(published_at: nil).count}"
    recaps
      .group(:profile)
      .order(:profile)
      .count
      .each { |profile, count| puts "  #{profile || "none"}: #{count}" }
  end
end
