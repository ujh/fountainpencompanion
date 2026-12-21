# Year in Review

The data layer of a yearly recap for members. What exists so far:

- the tables that will hold one frozen recap per member and one cohort row per year;
- the rules that tell what members did from what the system did on their account;
- the time window of a year, the population of members who get a recap, and their activity in the year;
- the cohort row of a year: frozen ranking histograms, the numbers of the community page and their trends
  over the years;
- the recap of one member: the cards of the private page, the subset a share card may show, an activity
  profile and the "Features to try" tips of the private page, with their check when the page is shown;
- the generation run that builds the cohort and every member's recap, and the rollout job that generates
  and releases the previous year in January without anyone's help, or any past year when started by
  hand;
- the member's private page, its release gate, and an admin preview of any member's recap;
- the public community page of the year and the pages' link preview tags;
- the community card (an SVG and a PNG of the community's year), stored in the DigitalOcean Spaces
  bucket, and the blog post that announces the year;
- sharing: a member publishes a share card with a revocable link, as a page and as an SVG image; a job
  renders it as two PNGs (with the member's avatar when they show their name), stores them in the
  bucket and renders them again whenever what they show changes; the member downloads or shares them;
- a preference that hides a member's ranking badges.

## Tables

`year_in_review_cohorts` holds one row per year (`year` is unique):

| Column          | Meaning                                                                       |
| --------------- | ----------------------------------------------------------------------------- |
| `generated_at`  | When the generation run built the cohort                                      |
| `cutoff_on`     | First day the run did not count: January 1 of the next year, or the generation date if earlier |
| `released_at`   | Release gate: `NULL` until the year is released (`YearInReviewCohort.released`) |
| `rules`         | The rules and thresholds the run used                                         |
| `distributions` | Frozen histograms for the ranked metrics                                      |
| `community`     | The numbers of the community page                                             |
| `user_count`    | Number of members with a recap                                                |
| `pending_user_ids` | Members of the latest generation run whose job has not finished yet; `{}` when done |
| `community_image_url` | Public URL of the community card PNG, stored once by the announcement (Announcement below) |
| `blog_post_id`  | The blog post that announces the year (`YearInReviewCohort#blog_post`); unique, a foreign key without cascade, so the post cannot be deleted while the cohort points to it |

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
| `share_images`               | The stored share card PNGs, `{"landscape" => {"key", "url", "preview"}, "story" => {...}, "run" => "<random>"}`; `{}` when none (Stored share images below) |

`YearInReview.released` returns the recaps of released cohorts. Deleting an account or destroying a
cohort deletes its recaps (`has_many :year_in_reviews, dependent: :delete_all`) and, once that is
committed, enqueues the deletion of their stored share images. The keys are read with the recaps locked
(`YearInReview.share_image_keys`, `SELECT ... FOR UPDATE`), so a run that stores images while they are
deleted waits, then finds no row and deletes its own uploads; `YearInReview.delete_with_share_images`
does the same in one transaction.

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
| `pens_added`, `pens_archived`               | Counts                                                                                       |
| `pens_cleaned`                              | Fills archived in the window, except those followed on the same day by a fill of the same pen and ink: a refill archives the old fill, which is not a clean |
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
row. It returns the cohort; `user_ids` then returns the eligible members.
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

#### Hiding the rankings

`users.preferences["year_in_review_rankings"]` (`User#year_in_review_rankings?`, on unless it is
`false`) is the member's choice. The account page shows it as a "Show my Year in Review rankings"
checkbox to members with a recap of a released year (admins: of any year), with a hidden `"0"` before
it, so unchecking sends `"0"`. `AccountsController` lists it in `PREFERENCE_KEYS` and casts it to a
JSON boolean (`BOOLEAN_PREFERENCE_KEYS`): `"0"`, `"false"` and `false` store `false`; `"1"`, `"true"`
and `true` store `true`; blank or `null` removes the key (on); anything else is a 400. The JSON API
takes the same values.

Turned off, the rankings are hidden when shown, not removed: the private page (and the admin preview of
that member) leaves out the rankings section and says "Your rankings are hidden" with a link back to
the account page, and `ShareCard#sections` drops the `rankings` section, so the share page, the
preview and both images have no badges (changing the choice renders the stored images again). The stored recap keeps its ranking cards, so turning the
choice on again brings them back without a rebuild. Members who hid their badges stay in the
histograms, which are built without looking at preferences. The rankings section of the private page links to
the account page's checkbox (`/account#year-in-review-rankings`).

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
| `top_inks`               | Up to 10 inks by distinct members who filled them, then fills: `name`, `hex`, `macro_cluster_id`, `members`, `fills`; the first is the most filled ink |
| `breakout_inks`          | Up to 10 inks new to FPC in the window: added in it, and by fewer than `EARLIER_MEMBERS_OF_NEW_INK` (5) non-spam members before it (private ones included), so a stray early entry does not make a new ink old; `first_added_on` is its first addition in the window; by public owners in the base population up to the cutoff: `name`, `hex`, `macro_cluster_id`, `owners`, `first_added_on`. Three or more of one release line (brand and line, without a trailing `#NN`) fold into `{release_line, ink_count, owners, median_owners, hexes, first_added_on}` |
| `most_added_inks`        | Up to 10 inks by the members in the base population who added a public copy in the window (new inks included), at least `named_item` of them: `name`, `hex`, `macro_cluster_id`, `members` |
| `rising_inks`            | Up to 10 inks not first added in the window (so never a breakout), added by at least `named_item` members, by how many more members added a public copy than in the same span of the year before (the window moved back one year), then members: `name`, `hex`, `macro_cluster_id`, `members`, `previous_members`. The gain is absolute, so a few members cannot turn a rare ink into the biggest climber |
| `colours`                | `families`: share of public fills per colour family (`ColorProfile.from_hex` of the ink's colour, else its cluster colour; fills without one left out); `swatches`: the 12 most filled inks |
| `brands`                 | `top`: up to 10 brands by public fills (`share` of public clustered fills); `long_tail`: `share` of fills outside the 10 brands with the most owners before the year, and `brands_filled` |
| `pens`                   | `top_models`: up to 10 pen models by members who filled them, among pens matched to a model; `model_coverage`: share of fills with a matched model |
| `rhythm`                 | `fills` and `usage`: `busiest` weekday and `shares` per weekday; `first_of_month`: share of fills on the 1st      |
| `built_by_the_community` | `review_submissions` (by people), `approved_reviews` (first submitted by people), `first_reviews_of_an_ink`, `first_on_fpc`, `loves_given`, `error_reports` as `{count, members}`; `contributors`: members who submitted a review, edited the catalogue, loved a review or reported a problem (`Community.contributor?`); `catalogue_edits`: `HumanEdits#totals` of eligible members, categories with at least 10 editors |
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

## Recap of a member

`YearInReview::Build.new(user:, cohort:).perform` builds one member's recap for the cohort's year and
saves it in one upsert on `(user_id, year)`, so two jobs for the same member cannot both insert a row: it
updates the member's row for that year if there is one (same id; `share_token`, `published_at` and
`share_options` stay as they are) and sets `cohort`, `profile`, `data`, `share_data` and
`generated_at`. It returns the saved recap, or `nil` without saving anything when the member is not
eligible. `attributes` returns the same values without saving (for a dry run), and `preview` an
unsaved `YearInReview` with them (for the admin preview), both `nil` when the member is not eligible.

The build uses the cohort's cutoff (`Window.for_cohort`), runs `Activity` for the member alone
(`user_ids: [user.id]`) and reads the member's inks, pens and fills with `YearInReview::Snapshot`. It
takes about 20 to 300 ms per member on the production copy, most of it in `Activity`, and up to about
0.9 s for members with thousands of inks. Rankings are read from the cohort's frozen histograms, so a
build never changes them.

### Data

`data` and `share_data` are stored with string keys:

| Key                | Content                                                                          |
| ------------------ | -------------------------------------------------------------------------------- |
| `schema_version`   | `1`                                                                              |
| `year`             | The cohort's year                                                                |
| `member_since`     | UTC sign-up date (`data` only)                                                   |
| `new_member`       | Whether the member signed up during the year                                     |
| `activity_profile` | `P1` to `P7`, see Profiles (`data` only)                                         |
| `favourite_pen`    | `share_data` only: the pen of the share card, see Share data                     |
| `sections`         | `your_year`, `collection`, `contributions` and `rankings`, each a list of cards  |
| `discover`         | `data` only: up to six tips, see Features to try                                 |

Each card is `{"type" => ..., "values" => {...}}`. A card is left out when its threshold is not met, and
counts of zero are left out of its values, so a page never shows a zero. "In the collection" means added
before the cutoff and not archived before it. An ink reference is `{name, collected_ink_id,
macro_cluster_id, hex, private}`: the name of the ink's macro cluster, or the member's own brand, line and
ink name when the ink is not clustered (or in an ignored micro cluster); `private` only when true. A pen
reference is `{name, collected_pen_id}` with the brand and model the member entered.

| Type                  | Section       | Threshold                                   | Values                                                                                                   |
| --------------------- | ------------- | ------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| `intro`               | your_year     | always                                      | `member_since` (year), `member_year` (1 in the sign-up year), `new_member`; new members also `joined_month` and `new_members` from the cohort |
| `days_with_ink`       | your_year     | a day with any event                        | `days`, `by_month` (12 numbers); never ranked                                                            |
| `fills`               | your_year     | 1 fill                                      | `fills`, `refills`, `unique_pairs`, `inks`, `pens`                                                       |
| `favourites`          | your_year     | 3 fills, and an ink or pen filled twice     | `ink`: the ink filled most often, adding up the member's inks of one macro cluster, with `fills`; `pen`: the pen filled most often, with `fills`. Each only when filled at least twice |
| `writing_days`        | your_year     | 10 usage days                               | `days`, `longest_streak`, `records`, `top_pairing` (`ink`, `pen`, `days`)                                |
| `finished_and_retired`| your_year     | any of the values                           | `samples_finished`, `bottles_retired`, `other_inks_retired`, `pens_rehomed`, `pens_cleaned` (without refills) |
| `suggester`           | your_year     | 1 run                                       | `runs`                                                                                                   |
| `collection`          | collection    | an item in the collection; existing members | `inks`, `inks_by_kind` (`other` for no kind), `pens`                                                     |
| `added`               | collection    | an item added; existing members             | Same keys, for the items added in the year (worded "added to FPC"); never ranked                         |
| `catalogued_so_far`   | collection    | an item added; new members                  | Replaces `collection` and `added`, with the values of `added`                                            |
| `palette`             | collection    | an ink in the collection with a colour      | `swatches`: up to 48 `{hex, collected_ink_id}`, one per colour, sorted by family, hue and lightness, sampled evenly when there are more; `families`: the top three `{family, share}` of the coloured inks; `family_count`; `coloured_inks`. Colours are never averaged |
| `top_brand`           | collection    | 3 inks of one brand                         | `brand` (brand cluster name, else the most used brand name), `inks`, `total_inks`, `brands`, `collected_ink_id` (the brand's ink with the lowest id); `share_data` also has `collected_ink_ids`, the sorted ids of every ink counted in `inks` |
| `inks_in_community`   | collection    | a public clustered ink in the collection    | `most_shared` and `rarest` (only with two or more inks): ink references with `owners`, the non-spam members with a public ink of the macro cluster added before the cutoff |
| `pens`                | collection    | a pen in the collection                     | `pens`, `brands`, `nib_mix`                                                                              |
| `nib_mix`             | collection    | a pen with a known nib; members with pens but no inks | `nib_mix`, which then leaves the `pens` card                                                   |
| `pens_in_community`   | collection    | a pen of a known model or brand             | `most_shared` and `rarest` pen model by `owners` (non-spam members with a pen of the model); without a model, the brand with most owners (`kind` `brand`): the pen's model's brand, or a `pens_models` row with the same brand text; no card when nobody has a pen of that brand's models |
| `still_with_you`      | collection    | existing members, an item added before the year | The oldest ink or pen in the collection: `item`, `since`, and its reference                          |
| `milestone`           | collection    | existing members, a milestone crossed       | `count`: the highest of 10, 25, 50, 100, 250, 500 and 1000 inks (archived ones included) crossed in the year; `ink`: the ink that reached it |
| `reviews`             | contributions | a review submitted or added                 | `Activity` `reviews`                                                                                     |
| `catalogue`           | contributions | an edited item                              | `items` and the `HumanEdits` categories; `reach`: other non-spam members with a public ink of the edited macro clusters |
| `first_on_fpc`        | contributions | a first ink                                 | `inks`, `members_since`, `examples`: up to three ink references with `members_since`, most followed first |
| `loves_and_reports`   | contributions | a love given or a problem reported          | `loves_given`, `error_reports`                                                                           |
| `contributor`         | contributions | `Community.contributor?`                    | `members`: the cohort's `contributors` count; no card when the cohort has none stored                   |
| `ranking`             | rankings      | a bucket from `ranking_bucket`              | `metric` (`fills`, `distinct_inks_filled`, `usage_days`), `bucket` (1, 5, 10, 25 or 50)                  |

Nib groups (`nib_mix`) come from `NibProfile.parse`: a stub, italic or other broad character is
`special`; otherwise the grade (`extra_fine` for UEF to EF, `fine`, `medium` for MF and M, `broad`,
`extra_broad` for BB and BBB), else the width class. Pens that are not fountain pens or have no nib are
left out.

### Profiles

`activity_profile` is the first that matches: `P1` 10 usage days; `P2` 3 fills; `P3` a fill, a clean or
a usage record; `P4` a new member who added items; `P5` an existing member who added items; `P6` archived
items; `P7` everyone else (contributions or suggester runs only). The `profile` column holds the same
value, or `welcome` when the member has fewer than four content cards (every card in `your_year`,
`collection` and `contributions` except `intro` and `contributor`).

### Share data

`share_data` is what a share card may show. It is built by the same card code for the `share` audience:

- every named or coloured value comes from public inks (`private = false`) only, and keeps its
  `collected_ink_id` so the page can drop it if the ink is private or gone by then: the favourite ink,
  the top pairing (a public pairing is looked up when the top one has a private ink), the palette, the
  top brand (which also keeps the ids of every ink it counted), the inks in the community, the oldest item (an ink), the first inks on FPC (counts include
  private ones) and the milestone ink (left out when private; the count stays);
- counts include private inks;
- pens are named only in `favourite_pen`, so the share card can hide the pen in one place: the pen
  filled most often in the year, else the newest pen in the collection, else none. The `favourites` card
  has no `pen`, the top pairing no `pen`, `still_with_you` only inks, and there is no
  `pens_in_community` card;
- there are no comments, tips or other members' names.

### Features to try

`YearInReview::Tips.new(window:, user_ids:).perform` picks the tips of the private page's "Features to
try" section: `{user_id => [tip]}`, up to six tips per member (`user_ids: nil` means every eligible
member; `Build` passes the member alone). It reads the member's current data, not the data at the cutoff,
because a tip is about what the member can still try. `eligible` returns every tip a member qualifies for,
before the cap. On the production copy it takes about 50 ms for one member and about 2 s for all 2,712
members of 2025.

Each tip belongs to a lane. Within a lane the order below is the order of the funnel (in `yours`: the
public name, then the newer review loves and problem reports, then the dashboard and the columns, which
most members would otherwise get first); a tip needs its prerequisite, so usage logging never goes to a member without a fill in the year and the suggester never
to a member without both active inks and active pens.

| Lane         | Tip                 | For members who                                                                 | Never used (the check)                              |
| ------------ | ------------------- | ------------------------------------------------------------------------------- | --------------------------------------------------- |
| `collection` | `add_pens`          | have an ink                                                                     | a pen (`pens`)                                      |
|              | `add_inks`          | have a pen                                                                      | an ink (`inks`)                                     |
|              | `first_fill`        | have an active ink and an active pen                                            | a fill (`fills`)                                    |
|              | `usage_logging`     | filled a pen in the year; values `pen` (the latest fill's pen) and `fills`      | a usage record (`usage`)                            |
|              | `clean_pen`         | have a fill                                                                     | a cleaned fill (`cleans`)                           |
|              | `refill`            | cleaned a fill                                                                  | a pen and ink filled twice (`refills`)              |
|              | `suggester`         | have an active ink and an active pen                                            | a suggester run in any state (`suggester`)          |
|              | `tags`              | have 20 active inks; value `inks`                                               | a tag on their inks (`tags`)                        |
|              | `archive_inks`      | have 10 inks                                                                    | an archived ink (`archived_inks`)                   |
|              | `archive_pens`      | have 5 pens                                                                     | an archived pen (`archived_pens`)                   |
| `community`  | `write_description` | have an active ink in a macro cluster without a description                     | a description edit, ink or brand (`descriptions`)   |
|              | `submit_review`     | have an active ink in a macro cluster without a review that is not rejected     | a review submission by people (`reviews`)           |
|              | `fix_ink_data`      | have an active clustered ink or filled one in the year                          | a name or colour fix (`ink_data`)                   |
| `yours`      | `public_name`       | everyone                                                                        | a public name (`public_name`)                       |
|              | `love_reviews`      | everyone                                                                        | a review love (`loves`)                             |
|              | `report_problem`    | everyone                                                                        | an error report (`error_reports`)                   |
|              | `dashboard`         | everyone                                                                        | saved dashboard widgets (`dashboard`)               |
|              | `hidden_columns`    | have 20 active inks                                                             | a `*_hidden_fields` preference (`hidden_columns`)   |
|              | `api`               | have 100 active inks                                                            | an API token (`api_tokens`)                         |
|              | `csv_export`        | have 50 active inks ("did you know"; cannot be measured)                        | none, it stays                                      |

The community tips name one of the member's inks (`macro_cluster_id`, `brand_cluster_id`, `ink`: the
macro cluster's name, `fills`: the member's fills of it in the year). Only clusters in a brand cluster
(for the link) and outside ignored micro clusters count. The pick is the cluster the member filled most
in the year, else the one with the newest active ink, else the lowest id; the description and review tips
pick among the clusters that still lack a description or a review, the data tip among all of them,
including clusters of inks archived since. Nothing links to an admin page or to the patron import, and
admins and patrons get the same tips as everyone else.

`arrange` orders the tips in turns, one per lane per turn (`collection`, `community`, `yours`), so the
first three come from three lanes when the member has tips in each and the next three are the "more
ideas". Each stored tip is `{"key", "lane", "values", "check"}`.

`YearInReview::Tip` holds the copy and links of every tip (`DEFINITIONS`): `title`, `text` (the values
filled in) and `links` (`label` and `path` from the route helpers). The values in `text` come from the
member's data (pen and ink names), so templates must escape them.

`YearInReview::Tips.still_relevant(user, data["discover"])` drops, when the page is shown, the tips
whose feature the member used since, plus the community tips whose ink got a description or a review
or no longer exists. It arranges the rest again and returns `tips`, `shown` (first three), `more` and
`empty_state?` (no tips left, or none stored). The checks come from `YearInReview::FeatureUse`, the same
definitions the generation uses: the public name, dashboard and column checks read the user record, and
the others are EXISTS subqueries in one query, so six stored tips cost one query. Tips with a key or check
this code no longer knows are dropped.

## Generation

Two Sidekiq workers on the `low` queue build a year:

- `GenerateYearInReviews` (`perform(year)`, run inline by the rollout) runs `BuildCohort` with the
  year's own cutoff (today's UTC date, at most January 1 of the next year), deletes the year's recaps of
  members who are not in the eligible set any more, and then pushes one `GenerateYearInReviewForUser`
  job per eligible member with `Sidekiq::Client.push_bulk`, 1,000 per call. It has no retries: a failed
  run is started again by the rollout. When `BuildCohort` fails, nothing is deleted or enqueued.
- `GenerateYearInReviewForUser.perform_async(cohort_id, user_id)` runs `Build` for the member and the
  cohort. It does nothing when the cohort is gone, and deletes the member's recap of that year when
  `Build` finds the member no longer eligible (for example marked as spam since the cohort was built).
  Because `Build` saves with one upsert, a job that runs twice, or two jobs for the same member at once,
  leave one row.

Stale recaps are found by member, never by `generated_at`: a second run keeps the cohort's id and
`released_at` and every eligible member's row with its `share_token`, `published_at` and
`share_options`, and only replaces the built values.

### Tracking a run

`BuildCohort` stores the eligible members' ids in the cohort's `pending_user_ids`, in the same update
that sets `generated_at`, before any member job is enqueued. Each `GenerateYearInReviewForUser` job
removes its member from the array (`YearInReviewCohort#member_generated`, one `array_remove` update)
once it is done: after saving the recap, after deleting the recap of a member no longer eligible, or
when the account is gone. A job that fails leaves its member pending until a retry succeeds; removing a
member twice changes nothing, so retries and duplicate jobs never count twice. The run is finished
(`generation_finished?`) when the array is empty. Running the generation again resets the array to the
new run's members and `generated_at` to the new time.

### Rollout

`YearInReviewRollout` is the only entry point; nothing else generates or releases a year. It runs on the
`low` queue without retries (the next run is the retry) in two ways:

- Every day at 05:00 UTC without a year (`config/sidekiq_schedule.yml`). It acts only from January 2
  to the end of February (UTC), and only on the previous calendar year; on other days it does nothing.
- By hand with a year, for example `YearInReviewRollout.perform_async(2025)` in a development console.
  A given year skips the date window. A year that is not over yet raises `ArgumentError` and changes
  nothing: its cohort would be generated again on every run, and releasing part of a year would keep
  the daily run from generating the whole year in January.

A run by hand follows the table below like any other run, so it only generates a year whose cohort is
missing or was generated during the year. The 2025 cohort of the development copy covers the whole year
and has no pending members (it was generated before the tracking existed), so
`YearInReviewRollout.perform_async(2025)` alone releases and announces it at once without generating
anything: the card goes to the local `spaces` bucket (see Image storage) and the post is published on
the development blog, with unread statuses for every member once Sidekiq runs `AfterBlogPostPublished`.
To try the generation, tracking and release on it, first move its cutoff into the year in a development
console, which keeps its id and its members' share settings:

```ruby
YearInReviewCohort.find_by(year: 2025).update!(cutoff_on: Date.new(2025, 12, 31))
YearInReviewRollout.perform_async(2025)
```

Nothing in the app takes a release back. To put the development copy back to an unreleased 2025 cohort
without an announcement afterwards, run this in the same console (destroying the post also removes its
unread statuses):

```ruby
cohort = YearInReviewCohort.find_by(year: 2025)
post = cohort.blog_post
cohort.update!(released_at: nil, community_image_url: nil, blog_post: nil)
post&.destroy!
```

Each run does one of these with the year's cohort:

| State of the year's cohort                              | What the run does                                          |
| ------------------------------------------------------- | ---------------------------------------------------------- |
| None                                                    | Runs `GenerateYearInReviews` for the year (cutoff January 1 of the next year) |
| Not released, `cutoff_on` before the year's end (generated during the year) | Runs `GenerateYearInReviews` again for the whole year |
| Not released, generation finished                       | Releases it                                                |
| Not released, members pending, `generated_at` at least 3 days ago (`GRACE_PERIOD`) | Releases it and reports the number of pending members to Honeybadger (`YearInReviewUnfinished`) |
| Not released, members pending, within the grace period  | Nothing                                                    |
| Released (by this run or an earlier one), not announced | Announces it (`YearInReview::Announce`, see Announcement)  |
| Released and announced (`YearInReviewCohort#announced?`: its blog post is published) | Nothing |

Both releases go through the private `release` method (`YearInReviewCohort#release!`). `release!` sets
`released_at` only while it is `NULL` and returns whether it did, so when two runs overlap only one of
them releases the year and reports pending members. The announcement is not tied to the run that
released: every run that finds the cohort released but not announced announces it, in the same run as
the release when that works, so a failed announcement is retried by the next check.

While the cohort is not released and announced after a run, the run schedules the next check of the
same year in 15 minutes (`FOLLOW_UP_DELAY`, with the year as argument, also when the daily run started
it), so the release follows the last member job without waiting for the next day. It schedules no
second check while one for the same year is already in Sidekiq's scheduled set. When the announcement
raises (for example the upload fails), the run schedules the check and then fails, so Honeybadger sees
the error and the year is tried again 15 minutes later, until the post is published. Once the year is
announced, or on a daily run outside the window, nothing is scheduled. So the year is generated on
January 2 at 05:00 and released and announced at the first check after every member job finished,
usually within the hour; a year with failed member jobs is checked every 15 minutes until the grace
period ends and it is released.

On the production copy (2025, one process, no Sidekiq) the cohort takes about 10 s and the 2,712 member
builds about 4 minutes in total, about 80 ms each.

### Checks around the rollout

Nothing has to be started by hand. Things worth a look:

1. Before January 2: check that the year has the activity the dev copy lacks: in
   `fly console -a fountainpencompanion`, `InkReviewLove.where(created_at: Time.utc(2026)...Time.utc(2027)).count`
   and the same for `ErrorReport`. Both features are newer than the dev copy, which has no loves and one
   report, so their card (`loves_and_reports`) and tips (`love_reviews`, `report_problem`) were only seen
   in specs.
2. Before January 2: set the Spaces credentials as Fly secrets (`fly secrets set DO_SPACES_KEY=...
   DO_SPACES_SECRET=... -a fountainpencompanion`). Without them the announcement fails in production
   with `SpacesUpload::MissingCredentials` (every 15 minutes, in Honeybadger) and the year stays
   released but unannounced until they are set.
3. Between the generation and the release, `/admins/year_in_reviews` (linked from the admin navigation)
   shows the cohort's generation and release times and its pending members; its admin preview, which
   works before the release, lets you spot-check a few recaps of each profile, and the community card
   as an SVG.
4. A Honeybadger `YearInReviewUnfinished` notice means the year was released with members whose job
   failed: they get the "Not enough ink this year" page instead of their recap. The failed jobs are in
   Sidekiq's dead set.

## Private page

`/year_in_review/:year` (`YearInReviewsController#show`) shows the signed-in member's recap of the year.
It reads the stored cohort and recap, runs the tips' check (one query) and the share preview's ink
check (one query when the share card names inks); it computes nothing else, so the page costs the same
few queries whatever the recap holds.

| Visitor                    | Before the release (`released_at` `NULL`) | After the release                        |
| -------------------------- | ----------------------------------------- | ---------------------------------------- |
| Logged out                 | 404                                       | Redirect to the community page           |
| Member with a recap        | 404                                       | The recap                                |
| Member without a recap     | 404                                       | "Not enough ink this year" page with the community's `hero` numbers and a link to the community page; no tips |
| Admin                      | Like a member after the release, with a "Not released yet" notice | Like a member              |
| Any year without a cohort  | 404                                       | 404                                      |

`YearInReviewCohort#visible_to?(user)` is the gate: released, or the user is an admin. The
`VisibleYearInReviewCohort` controller concern applies it to the private and the community page.

The page renders `data` only; `share_data` is for the share card. It links to the community page
above the recap. The sections come in a fixed order
(`your_year`, `collection`, `contributions`, `rankings`; `YearInReviewsHelper::YEAR_IN_REVIEW_SECTIONS`),
whatever order jsonb returns, and a section without cards is left out. Each card is rendered by the
partial its `type` names in `YearInReviewsHelper::YEAR_IN_REVIEW_CARD_PARTIALS`
(`app/views/year_in_reviews/cards/`); a type the allowlist does not know is skipped, so an old recap with a
retired card still renders. Every card element carries `data-card` with its type.

- Numbers are formatted with delimiters and words pluralised; values that are not stored are not
  mentioned, so a page never says "0".
- Everything members typed (ink, pen and brand names, the tips' text) is escaped by the templates.
- Inks with `"private" => true` show a "private" badge ("Private ink: only its owner sees its name").
- Swatches and the monthly bars of "Days with ink" are inline `style` attributes (the CSP allows inline
  styles); a swatch whose colour is not a six-digit hex colour is left out.
- Rankings read "Top 10% of FPC members who log fills" (or "who track writing days"), never a rank.

"Features to try" follows the recap: `YearInReview::Tips.still_relevant(member, data["discover"])` drops
what the member used since; the first three tips show, the rest sit in a "More ideas" disclosure
(`<details>`, no JavaScript). With no tips left the section points at what's new (review loves and
problem reports). The share step comes last (see Sharing). The styles live in
`app/javascript/stylesheets/year_in_review.scss`.

## Admin preview

`/admins/year_in_reviews` lists every cohort (generation time, cutoff, release, eligible members,
members whose job has not finished (`pending_user_ids`), recaps per profile) with up to three sample members per profile (`YearInReview.samples`, lowest user ids
first), shown by id only. Each links to `/admins/year_in_reviews/:year/users/:user_id`, which renders
that member's stored recap with the same partials in the application layout, released or not, without
the member page's "Only you can see this page". For a member without a stored recap it builds one with
`YearInReview::Build#preview` (unsaved; the one per-member aggregate on a web request, admins only), or
says that the member is not eligible or had no activity in the year. Below the recap, "Share images"
shows the member's landscape and story images with their current choices (name and pen, said above
them), through `year_in_review_share_card_image`: the stored PNG while it matches, else the SVG as a
`data:` URI.

Under each cohort's table the page shows the stored community image or, before the
announcement stored one, the community card drawn from the stored community data as an SVG `data:`
URI; and the blog post: its public page with the publication time once
published, its admin edit page while it is not published yet, or "No blog post yet".

## Community page

`/year_in_review/:year/community` (`YearInReviewCommunitiesController#show`) is the public page of the
community's year. It has the private page's release gate: before the release it is a 404 for everyone
but admins (who see the "Not released yet" notice); after it anyone can see it, logged in or not.
Logged-out visitors of `/year_in_review/:year` are redirected here after the release. Members get a
link to their own recap, visitors a log-in and a sign-up link. For logged-out visitors the page stores
`/year_in_review/:year` as Devise's return location, so logging in (from the page, the header or a
magic link opened in the same browser) brings a member to their own recap.

The page renders `cohort.community` only (string keys), in this order; a section, or a part of one,
that is not stored is left out, so a section below its privacy threshold simply does not show and the
page never says "0":

| Section                  | From                                  | Shows                                                                     |
| ------------------------ | ------------------------------------- | ------------------------------------------------------------------------- |
| `hero`                   | `hero`                                | Active members, fills, distinct inks filled                               |
| `numbers`                | `numbers`                             | Each count with the members behind it                                     |
| `top_inks`               | `top_inks`                            | "Most filled": the first (large swatch, members and fills), then the rest of the top 10 |
| `most_added_inks`        | `most_added_inks`                     | "Most added": each with the members who added it |
| `rising_inks`            | `rising_inks`                         | "Biggest climbers": each with the members who added it the year before and this year |
| `breakout_inks`          | `breakout_inks`                       | "Best newcomers": name and owners; a folded release line as its name, ink count, median owners ("about N each") and its swatches |
| `colours`                | `colours`                             | Family shares as bars in a generic colour per family; the swatch strip of the most filled inks |
| `brands`                 | `brands`                              | Top brands with their share of fills; the long tail share and brands filled |
| `pens`                   | `pens`                                | Top models by members, labelled "among pens matched to a model" with `model_coverage` |
| `rhythm`                 | `rhythm`                              | Busiest weekday and weekday shares for fills and usage; the 1st of the month |
| `built_by_the_community` | `built_by_the_community`              | Counts only, never names                                                  |
| `trends`                 | `trends`                              | One bar chart per series and per colour family, the rising colour        |

- Shares are stored as fractions and shown as percentages with at most one decimal.
- Names are escaped; swatches are inline `style` attributes and only six-digit hex colours are used.
- Links to ink (`/inks/:id`), brand (`/brands/:id`) and pen model (`/pen_models/:id`) pages are shown
  only for ids in `YearInReviewCohort#existing_link_ids`, called once per page (one query); a deleted
  item keeps its name without a link.
- Trends are plain CSS bars (no JavaScript, no chart library). A `nil` value is drawn as an empty,
  dashed gap, not as zero; each chart has an `aria-label` with every year's value. Every trend is
  labelled with `trends["note"]` ("based on data still in FPC"). Catalogue edits carry the caveat that
  edits are only recorded since mid-2023, and inks new to FPC that the first years are inflated because
  the catalogue was empty; the page shows no growth figures. Only the series named in
  `YearInReviewCommunitiesHelper::YEAR_IN_REVIEW_TRENDS` are shown, in that order; the colour families
  keep the stored order.

On the production copy the 2025 page takes two queries (the cohort and the links) and about 50 ms.

`/year_in_review/:year/community.svg` is the community card (see Community card), rendered from the
stored cohort with the same release gate. It is answered with `Cache-Control: max-age=300, private`,
and opening it does not become the page a logged-out visitor returns to after logging in. Formats other
than HTML and SVG are a 404.

## Community card

`YearInReview::CommunityCard.new(cohort)` draws the community's year as a 1200×630 card from
`cohort.community` only, so it names no member: "FPC <year> in ink", the `hero` numbers (members busy
with ink, fills, different inks filled; each only when stored and above zero), the inks and pens added
(`numbers`, `year_in_review_card_added`) and the leading colour family with its share of fills at the
top right, three columns under the numbers, all counted by the members who added the ink to their
collection (`year_in_review_card_highlights`, each ink at most once): "Best newcomer" (the first of
`breakout_inks`, a release line by its name and without a swatch), "Most added" (the first of
`most_added_inks` that is not the newcomer) and "Biggest climber" (the first of `rising_inks` that is
neither), shown in the order most added, climber, newcomer, each with a colour dot beside its label and its name fitted into its column
(`year_in_review_svg_fit`, below), a strip of the colour families as wide
as their shares across the top (the page's generic family colours), and "fpc.ink" with the FPC capybara
beside it, as on the share images (`year_in_review_svg_capybara`).

- `svg` renders `year_in_review_communities/card.svg.erb` (outside a request, through
  `ApplicationController.render`), the same template the SVG route renders. Like the share images it
  uses system font stacks, escapes text through ERB, removes characters XML does not allow and
  fits the ink names into their columns (`year_in_review_svg_fit`), draws only six-digit hex colours and only known
  colour families, so it stays well-formed XML whatever a name holds.
- `png` turns the SVG into a PNG with libvips (`ruby-vips`: `Vips::Image.svgload_buffer(svg)
  .pngsave_buffer`; librsvg draws the SVG and fontconfig finds the fonts). The production image installs
  `libvips42t64`, `fonts-dejavu-core` and `fonts-noto-cjk` (for the Japanese, Chinese and Korean in
  ink names; fontconfig falls back to it per character) in its final stage (`Dockerfile`), the
  development image has libvips and both fonts from its build stage, and CI's RSpec jobs install libvips
  and DejaVu (no spec draws CJK). Without a font the text would
  not be drawn: a spec compares the card with and without its text. `png` requires `vips` itself
  (the gem is `require: false`), so the eager-loaded web processes never load libvips; a spec
  (`spec/config/eager_load_spec.rb`) boots the app in a separate process and checks it.

## Image storage

Production disks are not kept across deploys, so nothing is written to `public/` there. `SpacesUpload`
puts a file into the DigitalOcean Spaces bucket the blog images live in. Each setting is the production
value unless the environment overrides it:

| Setting     | Production value                                        | Override                            |
| ----------- | ------------------------------------------------------- | ----------------------------------- |
| Bucket      | `fpc`                                                   | `DO_SPACES_BUCKET`                  |
| Endpoint    | `https://nyc3.digitaloceanspaces.com` (region `nyc3`)   | `DO_SPACES_ENDPOINT`                |
| Public URL  | `https://fpc.nyc3.cdn.digitaloceanspaces.com` (the CDN) | `DO_SPACES_PUBLIC_URL`              |
| Credentials | none (Fly secrets in production)                        | `DO_SPACES_KEY`, `DO_SPACES_SECRET` |

`SpacesUpload.new(key:, body:, content_type:).perform` uploads the file `public-read` with the given
content type and `SpacesUpload::CACHE_CONTROL` (a long, immutable public cache), or with
`max_age:` a public cache of that many seconds in the browser and at the CDN edge, and returns
`<public URL>/<key>`. The client sends checksums only where S3 requires them, as Spaces does not
accept every checksum newer AWS SDKs add. With an endpoint override it addresses the bucket in the path
(`<endpoint>/<bucket>/<key>`) instead of the host name. Without both credentials it raises
`SpacesUpload::MissingCredentials`, in every environment. Like libvips, the AWS SDK (`aws-sdk-s3`,
`require: false`) is loaded only when `SpacesUpload.default_client` builds a client, so the web
processes do not load it at boot; the same eager-load spec checks it. A web process loads it the first
time it sends a stored share image (see Share page and images). `default_client(env, options)` passes
further options to the client.

`SpacesDelete.new(keys:).perform` deletes each object (`DeleteObject`, one request per key; deleting a
missing object succeeds), and `SpacesDownload.new(key:).perform` reads one, or returns `nil` when it is
gone. The download is made inside a web request, so its client gives up sooner
(`SpacesDownload::TIMEOUTS`). The `DeleteSpacesObjects` job (queue `low`, retried by Sidekiq) runs `SpacesDelete`
for a list of keys; every deletion of share images goes through it.

In development `docker-compose up` starts a local S3 server in its place: the `spaces` service runs
SeaweedFS (`chrislusf/seaweedfs`, `weed mini`, telemetry off) with its data in the `spaces_data`
volume, creates the bucket `fpc` on start, and the one-shot `spaces-init` service then allows anonymous
reads on it (`s3.anonymous.set -bucket fpc -access Read` through `weed shell`; anonymous writes and
listings stay refused). Both steps are idempotent. `docker-compose.yml` gives the app, webpack and
Sidekiq containers the development credentials, the endpoint `http://spaces:8333` and the public URL
`https://spaces.fountainpencompanion.orb.local/fpc`, the OrbStack host of the `spaces` container,
so the browser loads the images the app uploaded, for example
`https://spaces.fountainpencompanion.orb.local/fpc/year-in-review/2025/community-<digest>.png`. The
container's `dev.orbstack.http-port: 8333` label has OrbStack's HTTPS proxy serve the S3 port; the
app's pages are HTTPS, and browsers block images from a plain `http://` URL on them.
Development goes through the same `aws-sdk-s3` client as production.

The test suite never talks to it: CI has no S3 server, so `spec/support/spaces_upload.rb` removes the
`DO_SPACES_*` variables when the suite boots and every spec that uploads passes or stubs an
`Aws::S3::Client` with `stub_responses` (or stubs the request with WebMock). Locally the specs see the
production defaults like on CI.

The community card's key is `year-in-review/<year>/community-<digest>.png`, the digest being the first
16 hex characters of the PNG's SHA-256, so a different image gets a different name and the long cache
never shows an old one. Share card images are stored under
`year-in-review/<year>/share/<share token>-<size>-<digest>-<run>.png` (Stored share images below).

The specs stub the bucket with `SpacesHelpers#stub_spaces` (`spec/support/spaces_upload.rb`): an
in-memory bucket behind a stubbed `Aws::S3::Client` that `SpacesUpload.default_client` returns, which
keeps what is put, answers gets and forgets what is deleted. `stub_gravatar` stubs the Gravatar
request with WebMock.

## Announcement

A blog post announces the year once it is released; both pages are a 404 for members before, and there
is no manual step. The rollout runs `YearInReview::Announce.new(cohort).perform` on a released cohort
until `announced?`. Each part happens once, however often it runs:

1. Without a stored `community_image_url` it renders the community card PNG, uploads it with
   `SpacesUpload` and stores the URL. Two overlapping runs upload the same file under the same key.
2. Under a row lock on the cohort (`with_lock`) it creates the blog post and stores `blog_post_id` in
   the same transaction, unless the cohort already has a post: an overlapping run waits and then finds
   it.
3. It publishes the post with `PublishBlogPost` unless it is published. If publishing failed, the next
   run publishes the post it created before rather than creating another.

A stored image or post is never replaced, so the owner may edit the post in the admin blog; the post
cannot be deleted while the cohort points to it: `BlogPost` has the cohort with
`dependent: :restrict_with_error` (the foreign key refuses it too), and the admin blog says "Blog post
was not deleted: Cannot delete record because a dependent year in review cohort exists" and keeps the
post and its reading statuses.

`PublishBlogPost.new(blog_post).perform` is also what the admin blog's Publish button runs: it sets
`published_at` only while it is `NULL` (one `UPDATE`), and only then enqueues
`AfterBlogPostPublished`, which gives every active member an unread status, so the blog's unread-post
alert shows the post once. It returns whether it published; the admin page says "Blog post was already
published" otherwise. The `UPDATE` and the enqueue share one transaction, and the job is pushed to
Redis before the transaction commits (the app does not use Sidekiq's `transactional_push!`), so a post
is never published without its members being told:

- If the process dies or Redis fails before the push, the transaction rolls back: the post stays
  unpublished, the cohort is not `announced?`, and the next rollout run publishes it and enqueues the
  job.
- If it dies after the push but before the commit, members get statuses for a post that is still a
  draft. `User#unread` (the alert) lists statuses of published posts only, so they see nothing until
  the next run publishes the post and enqueues the job again; `AfterBlogPostPublishedForUser` finds or
  creates the member's status, so nobody gets it twice and a status already read stays read.
- The job may run before the commit is visible; it does not check `published_at`, so it tells members
  either way.

`YearInReview::Announcement.new(cohort, image_url:)` writes the post from `cohort.community` only
(counts, no member names):

- title "FPC <year> in ink: the community's Year in Review";
- a short intro first, as the unread banner (`layouts/_main`), the post's `og:description` and the RSS
  feed cut their excerpt from the start of the body;
- the community card after it, `![title](image URL)`, so `BlogPost#first_image` makes it the blog
  post's `og:image`, and `BlogPostFormatter` keeps it (the CDN is not one of the app's hosts);
- the `hero` sentence of the community page and the inks and pens added; under "Inks of the year" the
  image's inks, as `year_in_review_card_highlights` picks them, with what they count: the members who
  added them to their collection (the climber's the year before and this year, the newcomer's month it
  was first added; a release line with its ink count and median owners); then, counted by fills, the
  most filled ink and the rest of the top five with the members who filled them; the leading
  colour family, and the colour strip explained when the post has the image; the "Built by the community" counts
  with the catalogue edits total;
- links to `/year_in_review/:year` ("see your <year> in ink", which takes each member to their own
  recap and its share step) and `/year_in_review/:year/community`, as absolute URLs on the
  `action_mailer` host (`www.fountainpencompanion.com` in production), over https where the app forces
  SSL.

Ink names are escaped for Markdown, so a name shows as typed and cannot add links, emphasis or HTML
(`BlogPostFormatter` sanitises the HTML anyway). A section without stored numbers is left out.

For the 2025 cohort of the production copy the PNG is about 60 KB; rendering it takes about 0.1 s and
uploading it to the local S3 server about 0.1 s.

## Link previews

Both pages set Open Graph and Twitter tags through `content_for :head` (`year_in_reviews/_meta`):
`og:title`, `og:description`, `og:url`, `og:image` (an absolute URL, 1200×630) and
`twitter:card=summary_large_image`. The community page's description has the `hero` numbers and the
most filled ink. The private page and the page without a recap share one generic description, with no
member data.

The share page has its own description and image (see Sharing).

`og:image` of the community page, the private page and the page without a recap is the year's
community card once the announcement stored it (`community_image_url`,
`year_in_review_community_og_image_url`). Before that, and on a share page without stored images, it is
the same static image: `public/images/year_in_review/community.png` (`year_in_review_og_image_url`),
so a new year needs no new image. The PNG is built from `community.svg` next to it (title, subtitle and a strip of generic colour
swatches; no year, no data) with ImageMagick on macOS. ImageMagick's own SVG renderer finds no fonts by
name, so the command passes the font file:

```
cd public/images/year_in_review
magick -font "/System/Library/Fonts/Supplemental/Georgia Bold.ttf" community.svg -strip PNG24:community.png
```

## Sharing

A member can publish a share card of their recap. It shows `share_data` only (see Share data), never
`data`, with the member's choices applied when it is shown, so changing a choice needs no rebuild.

### Publishing and choices

`YearInReview::UpdateShare.new(recap, params).perform` saves the member's choices and returns whether it
saved. `params` may hold:

| Key         | Effect                                                                                       |
| ----------- | -------------------------------------------------------------------------------------------- |
| `pen`       | Show the favourite pen (`share_options["pen"]`, on by default)                               |
| `name`      | Show the member's name (`share_options["name"]`, off by default)                             |
| `published` | True: publish, unless published already; false: stop sharing. Left out: no change            |

When it saved a change to the token or the choices of a recap that is published or still has stored
images, it enqueues `RefreshYearInReviewShareImages`, which renders the images for the new state or,
once sharing stopped, deletes them (Stored share images below).

Form values (`"1"`, `"0"`, `"true"`, `"false"`, blank) are cast to booleans and stored with string
keys; other keys are ignored. Publishing sets `share_token` to `SecureRandom.base58(24)` and
`published_at` to now; a recap that is already published keeps its token. Stopping clears both, so the
old link stops working at once, and publishing again issues a new token.

`PATCH /year_in_review/:year/share` (choices and publishing) and `DELETE /year_in_review/:year/share`
(stop sharing) go to `YearInReviewSharesController`. They change only the signed-in member's own recap
of that year (a `share` parameter that is not a set of choices changes nothing), have the private
page's release gate (404 before the release except for admins, 404
without a recap), send logged-out visitors to the log-in page and redirect back to the share step.

The share step at the end of the private page has the two choices (the pen choice only when the member
has a favourite pen; the name choice shows the public name, or "Anonymous" with a pointer to the account
page), a Publish button, and a preview of the landscape image, the same `<img>` as on the share page
(`year_in_review_share_card_image`, below), so it follows the choices as soon as they are saved, while
the stored PNG is rendered again in the background. Once published it shows the link with a copy
button (`data-copy-target`, the existing `copy-to-clipboard.js`; no inline JavaScript), a link to the
page, the stored images (Downloading and sharing the images below), plain share links to X (`twitter.com/intent/tweet`), Bluesky
(`bsky.app/intent/compose`) and Reddit (`reddit.com/submit`), a text with the link to copy for Mastodon
and anywhere else, and a "Stop sharing" button. The share text is "My <year> in ink on Fountain Pen
Companion" with the first two headline numbers; it never names an ink.

### What a share card shows

`YearInReview::ShareCard.new(recap)` is what the share image, its preview and the share page's link
preview tags are built from:

- `sections`: the cards of `share_data`, with every named or coloured ink field checked again. All ink
  ids in the cards are looked up with one query (`CollectedInk.where(id:, user_id:, private: false)`),
  and a field whose ink is private now, deleted or not the member's is dropped with its name, brand and
  colour: the favourite ink, the top pairing (the writing days stay), palette swatches, the most shared
  and rarest inks, the oldest item, the milestone ink (the count stays) and the first-on-FPC examples
  (the count stays). A card left without values is dropped. A reference without an ink id counts as not
  public.
- the top brand card is dropped as a whole unless every ink in its `collected_ink_ids` is still public
  and the member's, because its brand name and `inks` were computed from those inks: with one of them
  private, the card would still name the brand and count it. The ids
  go into the same query as every other ink id. A recap generated before `collected_ink_ids` was stored
  keeps the card while its representative `collected_ink_id` is public.
- other aggregates are frozen when the recap is generated and not checked again: the palette's
  `families`, `family_count` and `coloured_inks`, which count the public inks with a colour at that
  time; the top brand's `total_inks` and `brands` and the favourite ink's `fills`, which count public
  inks of the whole collection or of one ink cluster; and the collection and activity counts, which
  include private inks anyway. An ink made private
  later can still be part of a colour family's share; that tells nothing about which ink it was, so the
  swatches, the only per-ink colour values, are what is checked.
- pens are named only in `favourite_pen`, and only while `share_options["pen"]` is on; pen fields in
  other cards (`favourites` `pen`, the top pairing's `pen`, a pen as the oldest item,
  `pens_in_community`) are dropped even if stored. A pen deleted after the build keeps its stored name
  until the member turns the pen off.
- `name`: `User#public_name` ("Anonymous" without a name) only while `share_options["name"]` is on.

### Share page and images

`GET /y/:token` (`SharedYearInReviewsController`, a route of the main app, so it works on every host
the app answers, `fpc.ink` included) shows the landscape share image and none of the private page's
cards, notes or tips (`year_in_review_share_card_image`). It is the stored PNG (with the avatar) while
that PNG shows the current share card, and the SVG as a `data:` URI (without the avatar) otherwise:
before the PNG is stored, and between a change and the PNG rendered for it. Each stored image keeps
`preview`, the digest of its SVG without the avatar (`ShareImage#preview_digest`), and the page
compares it with the digest of the SVG it renders. Its alt text is the link preview description. The page heading
is "<year> in ink". It is a 404 when the token is unknown or no longer
published, when the owner is marked as spam or as a bot or has asked for their account to be deleted
(the members the population leaves out), and before the year's release (admins can see it, with
the "Not released yet" notice). The page has `<meta name="robots" content="noindex">` and an
`X-Robots-Tag: noindex` header, and link preview tags through `year_in_reviews/_meta`: the title names
the member only when they chose to, the description has up to three headline numbers (days with ink,
fills, different inks, writing days, then collection and contribution counts; never an ink name), and
`og:image` is the stored landscape PNG of the current link (its CDN URL,
`year_in_review_share_og_image_url`) with the description as its `og:image:alt`, or the static image
with the community alt text while none is stored. It reads the recap with its cohort and member in one query and
checks the inks with a second one.

`GET /y/:token.svg` is the share image, 1200×630; `?size=story` gives 1080×1920 (any other value gives
the landscape size, `YearInReview::ShareImage.size_for`). Both are ERB templates (`landscape.svg.erb`, `story.svg.erb`) built from the same
`ShareCard`, so they have the same privacy check and 404 rules. They show the year, the name when
chosen, how long the member has been on FPC ("Member since 2017 · 9th year on FPC", or "First year on
FPC", from the `intro` card; `year_in_review_share_tenure`) under the name or in its place, up to three
or four headline numbers (without the inks added, and the story leaves out the
numbers that would run into the favourite ink), the ranking badges, the inks and pens the member added
("12 inks added", `year_in_review_share_added`) beside them, a badge for each kind of contribution without its numbers
(`SharedYearInReviewsHelper::YEAR_IN_REVIEW_SHARE_BADGES`: "Reviewer", "Catalogue editor", "First on
FPC", "Helping hand", "Community builder", each a pill with a tilted crown on its top left corner,
`shared_year_in_reviews/_badges.svg.erb`; what does not fit the row is left out), the favourite ink
with its swatch, the favourite pen when chosen, a strip of palette swatches along the top, and the FPC
capybara (`public/images/capybara/capybara_square,w_200.png`, embedded as a `data:` URI by
`year_in_review_svg_capybara`, so the PNG needs no other file). Text
uses system font stacks (no web fonts) and goes through ERB escaping; characters XML does not allow are
removed, ink and pen names are shown in full (`year_in_review_svg_fit`, below), other long text is truncated (`year_in_review_svg_text`), and only
six-digit hex colours are
drawn, so the image stays well-formed XML whatever members typed. The response is `image/svg+xml` with
`Cache-Control: max-age=300, private`, so a link that was stopped stops showing within five minutes even
where a browser kept a copy. The SVG route never has the avatar: only the stored PNGs do.

`year_in_review_svg_fit(text, width:, top:, bottom:, max_font:)` fits a name into its box: from the
largest size down, one pixel at a time, it wraps the name at spaces, then also inside words (at a
capital after a lowercase letter, TheCoffee·MonsterzCo, or after a hyphen or slash) where that keeps it
larger, and takes the first size at which every line fits. A word wider than the box breaks at those
points, then between letters. Widths are estimated per character (`year_in_review_svg_ems`: capitals,
digits and spaces apart, CJK characters a full em), slightly on the wide side. Only a name that does
not fit at the smallest size (12 px; over about 230 characters in a community card column, longer than
any ink in the catalogue) is cut.

`GET /y/:token.png` (`?size=story` as above) sends the stored PNG of that size through the app: the
controller reads it from the bucket with `SpacesDownload` and answers with `send_data` as an attachment
named `fpc-<year>.png` or `fpc-<year>-story.png`, with `Cache-Control: private, no-store` and the same
404 rules as the page. It is also a 404 while no image is stored for the current link
(`YearInReview#share_image` accepts only a key with `/share/<current token>-`, so images of an earlier
link never count) and when the file is gone from the bucket. Serving the bytes from the app's own
origin is what lets `<a download>` name the file (browsers ignore it for other origins) and lets the
share button `fetch` the file (the CSP's `connect-src` allows only the app's origin).

### Stored share images

The share card images are rendered on the server and stored in the bucket, never in a web request.
`RefreshYearInReviewShareImages.perform_async(recap_id)` (queue `low`) runs
`YearInReview::StoreShareImages.new(recap).perform`, which renders from the recap's current state, so
duplicate jobs are harmless:

- For a recap that is published and whose owner is listed (`YearInReview#publicly_shared?`: not spam,
  not a bot, no deletion request; the release does not matter), it renders both sizes with
  `YearInReview::ShareImage`: the share SVG templates through `ApplicationController.render`, from
  `YearInReview::ShareCard`, so every rule of What a share card shows applies, then libvips turns each
  SVG into a PNG (`png` requires `vips` itself, like the community card). The key is
  `year-in-review/<year>/share/<share token>-<size>-<digest>-<run>.png`, the digest being the first 16
  hex characters of the SHA-256 of the SVG and the run a random value new for every run. A size whose
  stored key has the same token and digest is neither rasterised nor uploaded again; the others are
  uploaded with `SpacesUpload`.
- For any other recap (sharing stopped, owner marked as spam or a bot, deletion requested), the result
  is no images.

It then stores the result in `share_images` with one `UPDATE` that applies only while `share_images`
still holds what it read and, when it rendered, the token is still the one it rendered for and the
owner is still listed. A rendered result always carries a new random `run`, so every run that renders
writes the row even when the images are unchanged: a run that read an older state (the name on, an ink
still public) and finishes after a newer run then no longer matches, instead of storing what the member
has since hidden. If the `UPDATE` applies, it enqueues `DeleteSpacesObjects` for the stored files that
are no longer used, so the old files are deleted only after the new ones are stored. If the recap
changed meanwhile, it leaves what is stored, deletes the files it uploaded, and the job enqueues
itself again to render from the newer state, up to `RefreshYearInReviewShareImages::MAX_ATTEMPTS`
runs; after the last one it reports `YearInReviewShareImagesNotStored` to Honeybadger and stops. A recap that is not shared and has
nothing stored is left alone.

As every run uploads under names of its own, no two runs upload the same file: a pending
`DeleteSpacesObjects` job, or a run that deletes its own uploads after its `UPDATE` did not apply, never
removes a file that another run stores. A run keeps a stored file only while the row still holds it,
which the `UPDATE` checks.

#### The avatar

When the member shows their name and has one (`ShareCard#avatar?`: the name choice is on and the
member is not Anonymous), `YearInReview::ShareAvatar` fetches their Gravatar on the server
(`User#profile_image_url(size: ShareAvatar::SIZE)`, `d=identicon`, which `AccountsHelper#profile_image_url`
uses too), waiting at most `OPEN_TIMEOUT` to connect and `READ_TIMEOUT` to read, and reading at most
`MAX_BYTES`. It keeps only PNG or JPEG
bytes (by their signature, not by the address or the content type) and returns them as a
`data:image/png;base64,...` (or `image/jpeg`) URI, which the templates draw in a circle left of
"by <name>". librsvg draws `data:` images and does not load other addresses. A failed, slow, oversized
or non-image answer gives `nil`, and the card is drawn without the avatar. The Gravatar address and the
email hash never reach any output: only the image's pixels end up in the PNG, and the page, the SVG
route and `og:image` never have them.

#### When the images are rendered again

| Change | Where | What runs |
| ------ | ----- | --------- |
| Publishing, publishing again (a new token, so new files), changing the pen or name choice | `UpdateShare` | `RefreshYearInReviewShareImages` |
| Stopping sharing | `UpdateShare` | `RefreshYearInReviewShareImages`, which deletes the files and clears `share_images` |
| The member's name, email (the avatar), spam or bot flag, deletion request, or ranking choice changes | `User` `after_update_commit` | `RefreshYearInReviewShareImages` for each published recap of the member (one query) |
| An expired deletion request is cleared (`update_all`, no callbacks) | `CleanUp` | `RefreshYearInReviewShareImages` for each published recap of those members |
| An ink is made private or public, or deleted | `CollectedInk` `after_commit` | `RefreshYearInReviewShareImages` for each published recap of the member whose `share_data` refers to the ink (`ShareCard.ink_ids`, one query on the member's recaps) |
| A recap is built again | `GenerateYearInReviewForUser` | `RefreshYearInReviewShareImages` when the recap is published |
| A recap is deleted by the generation (member no longer eligible) | `GenerateYearInReviews`, `GenerateYearInReviewForUser` | `DeleteSpacesObjects` for its files (`YearInReview.delete_with_share_images`) |
| The account is deleted | `User` `before_destroy` and `after_destroy_commit` | `DeleteSpacesObjects` for the files of every recap of the member |

Renaming an ink, changing its brand or colour, or archiving it renders nothing: the share card shows
the name, brand and colour frozen in `share_data` when the recap was built, so its images would not
change.

Until the job ran, the share step, the share page's `og:image` and the PNG download keep the images of
the previous state (a few seconds with Sidekiq running).

Share images are uploaded with `max_age: YearInReview::ShareImage::MAX_AGE` (five minutes) instead of
the long cache: `Cache-Control: public, max-age=300` for browsers, and the `max-age` custom metadata
that sets the CDN's edge cache TTL for that file (the CDN ignores `Cache-Control` and otherwise uses the
endpoint's TTL). A deleted file can be served from the CDN or a browser cache for up to five minutes.
The names cannot be guessed (they hold the 24-character share token and a digest), and nothing links
to them once they are replaced or deleted.

### Downloading and sharing the images

While both stored images of the current link are there (`YearInReview#share_images_ready?`), the
share step of a published card shows a "Download image" and a "Download story image" link to
`/y/:token.png` and `/y/:token.png?size=story` with a `download` attribute (`fpc-<year>.png`,
`fpc-<year>-story.png`; `SharedYearInReviewsHelper#year_in_review_share_images`). They are plain links,
so downloading needs no JavaScript. Until then it says "Your image is being prepared. Reload this page
in a moment to download or share it." instead, which is also what it says right after publishing again.

Where the browser can share files, `app/javascript/src/year-in-review-share-image.js` (set up from
`application.js`; no inline JavaScript, as the CSP allows scripts from the app's own origin and nonces
only) shows a "Share image" and a "Share story image" button next to them. Browsers allow
`navigator.share` only right after a click, so the script `fetch`es both PNGs from the same-origin
route when the page loads, and a click hands `navigator.share` a `File` built from the PNG with the
share text and link. The buttons show only when `navigator.canShare` accepts a PNG file. If the
browser turns the actual file down, the image is downloaded through a temporary `<a download>` to the
same route instead; a cancelled share sheet says nothing, and other failures (also a PNG that did not
load, which is fetched again on the next click) show a message under the buttons.
