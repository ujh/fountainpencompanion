# Year in Review

The data layer of a yearly recap for members. What exists so far:

- the tables that will hold one frozen recap per member and one cohort row per year;
- the rules that tell what members did from what the system did on their account;
- the time window of a year, the population of members who get a recap, and their activity in the year.

Nothing generates or shows a recap yet.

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
