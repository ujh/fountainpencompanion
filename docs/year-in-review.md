# Year in Review

The data layer of a yearly recap for members. What exists so far:

- the tables that will hold one frozen recap per member and one cohort row per year;
- the rules that tell what members did from what the system did on their account;
- the time window of a year, the population of members who get a recap, and their activity in the year;
- the cohort row of a year: frozen ranking histograms, the numbers of the community page and their trends
  over the years.

Nothing builds the per-member recaps or shows anything yet.

## Tables

`year_in_review_cohorts` holds one row per year (`year` is unique):

| Column          | Meaning                                                                       |
| --------------- | ----------------------------------------------------------------------------- |
| `generated_at`  | When the generation run built the cohort                                      |
| `cutoff_on`     | First day the run did not count: January 1 of the next year, or the generation date if earlier |
| `released_at`   | Release gate: `NULL` until the owner releases the year (`YearInReviewCohort.released`) |
| `rules`         | The rules and thresholds the run used                                         |
| `distributions` | Frozen histograms for the ranked metrics                                      |
| `community`     | The numbers of the community page                                             |
| `user_count`    | Number of members with a recap                                                |

`year_in_reviews` holds one recap per member and year (unique on `user_id, year`). `year` always equals
the cohort's year (validated).

| Column                       | Meaning                                                                    |
| ---------------------------- | -------------------------------------------------------------------------- |
| `user_id`, `year_in_review_cohort_id` | The member and the cohort (`YearInReview#cohort`)                 |
| `profile`                    | Activity profile, for QA and sampling                                      |
| `data`                       | The private recap                                                          |
| `share_data`                 | The subset that the share card may show                                    |
| `share_options`              | The member's share card choices, default `{"pen": true, "name": false}`; read with string keys |
| `share_token`                | Token of the share link, unique, `NULL` while not published                |
| `published_at`, `generated_at` | When the share link was published; when the recap was built             |

`YearInReview.released` returns the recaps of released cohorts. Deleting an account deletes its recaps
(`User has_many :year_in_reviews, dependent: :delete_all`); destroying a cohort deletes its recaps.

## System activity

Some activity looks like a member's but was done by the system or by the admin's tools. Year in Review
counts only what people did, and the rules live in one place each.

### Review submissions

`InkReviewSubmission.automatic` and `InkReviewSubmission.by_people` split every submission into exactly
one of the two scopes. A submission is automatic when:

- its `extra_data` has the key `explanation`, even with a `null` value (the review finder, the admin
  "missing reviews" tool and the review rake tasks set it); or
- it was submitted by an admin before `InkReviewSubmission::EXPLANATION_KEY_ADDED_AT`
  (2025-05-24 15:02:08 UTC). Before that the key did not exist, and every automatic path submitted as
  the owner's account.

The admin rule reads today's `users.admin` flag, not a user id. Both scopes are NULL-safe: a `NULL`
`extra_data` counts as having no key and a `NULL` admin flag as not an admin, so `by_people` is the exact
complement of `automatic`.

### Catalogue edits

`YearInReview::HumanEdits` counts the edits members made to ink (`MacroCluster`) and brand
(`BrandCluster`) pages. A paper trail version counts when its event is `update` and its `whodunnit`,
compared as text, is the id of an existing user who is not marked as spam. Only the public ink and brand
edit forms set `whodunnit`, so all system, agent, merge and admin edits (`whodunnit` `NULL`) are left out,
while the admin's own edits through the public forms count. Edits on clusters that were destroyed later
still count.

`YearInReview::HumanEdits.new(from:, to:, user_ids: nil)` takes UTC times (`to` exclusive) and
optionally limits the result to some users. It sorts each version by the top-level keys of its YAML
`object_changes`:

| Category                   | Item           | Changed field                                                       |
| -------------------------- | -------------- | ------------------------------------------------------------------- |
| `ink_descriptions`         | `MacroCluster` | `description`                                                       |
| `first_ink_descriptions`   | `MacroCluster` | `description`, from empty or `NULL`                                 |
| `brand_descriptions`       | `BrandCluster` | `description`                                                       |
| `first_brand_descriptions` | `BrandCluster` | `description`, from empty or `NULL`                                 |
| `name_fixes`               | `MacroCluster` | `manual_brand_name`, `manual_line_name`, `manual_ink_name`, `line_name_is_empty` |
| `colour_cleanups`          | `MacroCluster` | `ignored_colors`                                                    |

A description counts only when its new value is not empty: an edit that empties or removes a
description still counts in `all`, but not as a description. A version that changes several fields
counts in each of their categories. Counts are distinct items, not versions:

- `counts_by_user` returns `{user_id => {"all" => items, category => items, ...}}`;
- `totals` returns `{"all" | category => {"versions", "editors", "items"}}` for the community numbers.

## The year

`YearInReview::Window.new(year:, cutoff_on:)` is the time span a run counts: from January 1 of the
year up to, but not including, the cutoff. The cutoff is `cutoff_on` clamped to the year: a run during
the year stops at that date, a run after the year at January 1 of the next year. A per-member build
uses the cohort's stored cutoff (`YearInReview::Window.for_cohort(cohort)`) and never recomputes it.

Everything is in UTC, whatever `Time.zone` the request runs in (`Time.utc`, `Date.new`):

- date columns (`inked_on`, `archived_on`, `used_on`) count when they are in `dates`
  (`year_start...cutoff`), so future-dated fills, cleans and usage are left out until the cutoff
  passes them;
- timestamps (`created_at`) count when they are in `times`, and their day is their UTC date.

## Population

`YearInReview::Population.new(window:, user_ids: nil).perform` returns the ids of the members who get a
recap, sorted. They are the base population with at least one event in the window.

The base population (`YearInReview::Population.base_users(window)`) is every user who is not spam, not a
bot (a `NULL` flag counts as not set), has confirmed their email, has not asked for their account to be
deleted, and signed up before the end of the year. The sign-up gate leaves out people who joined later
and backdated fills or usage into the year.

| Event                | Source                                                           | Left out                                              |
| -------------------- | ---------------------------------------------------------------- | ----------------------------------------------------- |
| `inks_added`         | `collected_inks.created_at`                                      |                                                       |
| `pens_added`         | `collected_pens.created_at`                                      |                                                       |
| `inks_archived`      | `collected_inks.archived_on`                                     |                                                       |
| `pens_archived`      | `collected_pens.archived_on`                                     |                                                       |
| `fills`              | `currently_inked.inked_on`                                       |                                                       |
| `pens_cleaned`       | `currently_inked.archived_on`                                    |                                                       |
| `usage`              | `usage_records.used_on`, member through `currently_inked`        |                                                       |
| `review_submissions` | `ink_review_submissions.created_at`                              | `InkReviewSubmission.automatic`                       |
| `catalogue_edits`    | `YearInReview::HumanEdits#versions`                              | edits without a member `whodunnit`                    |
| `loves_given`        | `ink_review_loves.created_at`                                    |                                                       |
| `error_reports`      | `error_reports.created_at`                                       |                                                       |
| `suggester_runs`     | `agent_logs` owned by a `User`, named `PenAndInkSuggester`       | rejected runs, runs of admins, every other agent (the spam classifier's logs are owned by users too) |

`events` returns each event as a relation already limited to the window, the base population and
`user_ids`, with the member and date columns to read. `dates_by_event` holds the distinct dates of each
event per member, and `event_dates` their union. `user_ids` only narrows the population; the base
population rules still apply to the given members.

## Activity

`YearInReview::Activity.new(window:, user_ids: nil).perform` returns `{user_id => row}` for every
member of the population, with one query per feature for all members at once (about a second for a whole
year on the production copy; a tenth of a second for one member). The per-member build passes
`user_ids: [user.id]`: rules that compare members (who was first, loves from others) still look at
every member, so a member's row is the same in both runs.

| Key                                         | Meaning                                                                                       |
| ------------------------------------------- | --------------------------------------------------------------------------------------------- |
| `member_since`, `new_member`                | UTC sign-up date, and whether it is in the year                                              |
| `active_days`, `active_days_by_month`       | Distinct dates of all events, and per month (12 numbers)                                     |
| `fills`                                     | Fills in the window                                                                          |
| `refills`                                   | Fills of a pen and ink pair the member had filled before, at any time                        |
| `unique_pairs`                              | Distinct pen and ink pairs filled                                                            |
| `distinct_inks_filled`                      | Distinct inks filled: the macro cluster where the ink has one (outside an ignored micro cluster), otherwise the ink itself |
| `distinct_pens_filled`                      | Distinct pens filled                                                                         |
| `usage_records`, `usage_days`               | Usage records, and their distinct dates                                                      |
| `longest_usage_streak`                      | Most consecutive usage days inside the window                                                |
| `top_pairing`                               | Pen and ink used on the most days (ties: lowest ink id, then pen id), with the ink's `private` flag; `nil` without usage |
| `inks_added`, `inks_archived`               | Inks by kind (`bottle`, `sample`, `cartridge`, `swab`, `other` for a blank kind)              |
| `pens_added`, `pens_archived`, `pens_cleaned` | Counts                                                                                     |
| `reviews`                                   | See below                                                                                    |
| `catalogue_edits`                           | `YearInReview::HumanEdits` items per category, zeros when none                               |
| `loves_given`, `error_reports`, `suggester_runs` | Counts of the events above                                                              |
| `first_on_fpc`                              | See below                                                                                    |

`reviews`:

- `submitted`: submissions by people;
- `added`: approved reviews (status at build time) whose first submission, among everyone's and the
  system's, is the member's submission by people in the window;
- `inks`: distinct inks (macro clusters) of those reviews;
- `first_review_inks`: inks for which one of those reviews is the oldest approved review;
- `loves_received`: loves in the window on those reviews from other members of the base population.

`first_on_fpc` lists the inks the member was the first to add to FPC: for each macro cluster, the oldest
ink of a non-spam member in a micro cluster that is not ignored, when it was added in the window. Each
entry has the `collected_ink_id`, the `macro_cluster_id`, the ink's `private` flag (private inks may only
be named on the member's private page) and `members_since`, the other non-spam members who added the
ink before the cutoff. `members_since` next to `inks` counts each of those members once.

## Cohort

`YearInReview::BuildCohort.new(year:, cutoff_on: Time.now.utc.to_date).perform` builds the window, runs
`Activity` for every eligible member once, adds the trends of every year, and writes the year's cohort
row. It returns the cohort.
`attributes` returns the same values without saving (for a dry run). A second run for the same year
updates the same row (same id) and keeps `released_at`; other years are not touched.

| Column          | Value                                                                                      |
| --------------- | ------------------------------------------------------------------------------------------ |
| `cutoff_on`     | `window.cutoff`: the date the run was given, clamped to the year                           |
| `generated_at`  | When the run ran                                                                           |
| `user_count`    | Eligible members (the population)                                                          |
| `rules`         | Rule version, cutoff, population and system rules in words, thresholds, ranked metrics     |
| `distributions` | Histograms of the ranked metrics                                                           |
| `community`     | The community page numbers and their trends (below)                                        |

Everything is frozen: data added, changed or deleted after the run changes nothing in the row until the
next run.

### Rankings

The ranked metrics are `fills`, `distinct_inks_filled` and `usage_days` (from `Activity`). Each
histogram covers the eligible members with at least one of the metric, the admin included, and is stored
as `{"n" => people, "hist" => [[value, people], ...]}` sorted by value: arrays, so values stay numbers
in jsonb. A metric with fewer than 50 people (`BuildCohort::DISTRIBUTION_MIN_PEOPLE`) gets no histogram,
so nobody is ranked on it.

- `YearInReviewCohort#top_share(metric, value)` is the share of the histogram's people whose value is at
  least `value` (ties count as at least). A value missing from the histogram (a late build) is looked up
  the same way. It is `nil` for `nil` or 0 and for a metric without a histogram.
- `YearInReviewCohort#ranking_bucket(metric, value)` is the smallest of Top 1, 5, 10, 25 and 50 (%) that
  holds the share, compared exactly, or `nil` below the top half.

### Community numbers

`YearInReview::Community.new(window:, activity:).perform` computes the `community` hash from the
`Activity` rows and the `Population` events, so it counts the same members and leaves out the same
system activity (automatic review submissions, edits without a member `whodunnit`, admin and rejected
suggester runs). Counts include private inks. Everything that names or colours an ink, or derives from
inks (top inks, breakout inks, colour families, brands, distinct inks filled), counts public inks
(`private = false`) in micro clusters that are not ignored only. Contributors are never named.

Privacy thresholds (`Community::THRESHOLDS`), applied when building, so nothing below them is stored:

| Threshold         | Minimum                                                         |
| ----------------- | --------------------------------------------------------------- |
| `named_item`      | 20 distinct members behind a named ink, brand or pen model      |
| `breakout_owners` | 25 distinct owners of a breakout ink                            |
| `aggregate`       | 10 members behind any count or share; otherwise it is left out  |
| `day_level`       | 50 members behind a day-level fact (fills on the 1st)           |

| Key                      | Content                                                                                                         |
| ------------------------ | --------------------------------------------------------------------------------------------------------------- |
| `hero`                   | `active_members` (eligible), `fills`, `distinct_inks_filled` (public macro clusters)                            |
| `numbers`                | `fills`, `usage_records`, `inks_added`, `pens_added`, `samples_finished`, `pens_rehomed`, `new_members`, each `{count, members}` |
| `top_inks`               | Up to 10 inks by distinct members who filled them, then fills: `name`, `hex`, `macro_cluster_id`, `members`, `fills`; the first is the ink of the year |
| `breakout_inks`          | Up to 10 inks first added to FPC in the window (oldest ink of a non-spam member in the cluster, private ones included), by public owners in the base population up to the cutoff: `name`, `hex`, `macro_cluster_id`, `owners`, `first_added_on`. Three or more of one release line (brand and line, without a trailing `#NN`) fold into `{release_line, ink_count, owners, median_owners, hexes, first_added_on}` |
| `colours`                | `families`: share of public fills per colour family (`ColorProfile.from_hex` of the ink's colour, else its cluster colour; fills without one left out); `swatches`: the 12 most filled inks |
| `brands`                 | `top`: up to 10 brands by public fills (`share` of public clustered fills); `long_tail`: `share` of fills outside the 10 brands with the most owners before the year, and `brands_filled` |
| `pens`                   | `top_models`: up to 10 pen models by members who filled them, among pens matched to a model; `model_coverage`: share of fills with a matched model |
| `rhythm`                 | `fills` and `usage`: `busiest` weekday and `shares` per weekday; `first_of_month`: share of fills on the 1st      |
| `built_by_the_community` | `review_submissions` (by people), `approved_reviews` (first submitted by people), `first_reviews_of_an_ink`, `first_on_fpc`, `loves_given`, `error_reports` as `{count, members}`; `catalogue_edits`: `HumanEdits#totals` of eligible members, categories with at least 10 editors |
| `trends`                 | Year-over-year series from 2017 to the cohort year (see Trends below)                                           |

Names, hexes and counts are stored as they were at the run. Ids are for links only: a page links an
item only if it still exists. `YearInReviewCohort#existing_link_ids` collects every `macro_cluster_id`,
`brand_cluster_id` and `pens_model_id` in `community` and returns the ones that still exist,
`{"macro_cluster_id" => Set, ...}`, with one query.

### Trends

`YearInReview::Trends.new(window:).perform` computes `community["trends"]`: one value per year for every
year from 2017 (the first year with members; fills dated 1970 or 2006 to 2016 are left out) up to the
cohort year. Earlier years count in full (cutoff January 1 of the next year); the cohort year uses the
cohort's cutoff. Each year runs `Population` with its own window, so each year has its own sign-up gate
(a member who joined in 2024 and backdated a fill into 2023 is not counted in 2023) and leaves out the
same system activity as the cohort year. The numbers are computed with today's data, so they are lower
bounds: deleted accounts, inks and fills are gone, and paper trail versions exist only since mid-2023.
All years together take about ten seconds on the production copy.

| Key             | Content                                                                                            |
| --------------- | -------------------------------------------------------------------------------------------------- |
| `years`         | The years of the series, from the first one with a value                                           |
| `series`        | `{name => [value per year]}`; the names are below                                                  |
| `colour_shares` | `[{family, shares: [share per year]}]`: `Community.colour_families` of each year (public fills in micro clusters that are not ignored), ordered by the cohort year's share |
| `rising_colour` | The family whose share grew most from the year before to the cohort year: `family`, `share`, `previous_share`, `change`; absent when none grew |
| `note`          | `"based on data still in FPC"`, for the page                                                       |

| Series               | Count                                                                                      | Members behind it  |
| -------------------- | ------------------------------------------------------------------------------------------ | ------------------ |
| `members_active`     | Eligible members (`Population#perform`)                                                    | the same           |
| `fills`              | Fills                                                                                      | members who filled |
| `members_who_filled` | Members with a fill                                                                        | the same           |
| `usage_records`      | Usage records                                                                              | writers            |
| `usage_writers`      | Members with a usage record                                                                | the same           |
| `brands_filled`      | Distinct brand clusters of public fills in micro clusters that are not ignored             | their fillers      |
| `inks_added`         | Inks added                                                                                 | members who added  |
| `pens_added`         | Pens added                                                                                 | members who added  |
| `review_submissions` | Review submissions by people (`InkReviewSubmission.by_people`)                             | submitters         |
| `approved_reviews`   | Approved reviews first submitted by people (`Activity.first_submissions_of_approved_reviews`) | submitters      |
| `catalogue_edits`    | `HumanEdits` versions                                                                      | editors            |
| `inks_first_on_fpc`  | Inks first added to FPC (`Activity.first_clustered_inks`), private ones included           | members who added  |

In the cohort year every series equals the matching community number. A year's value is `nil` when fewer
members than the `aggregate` threshold are behind it, and so is a colour family's share. A series or colour
family with a value in at most one year is dropped, as are the leading years without any value.
