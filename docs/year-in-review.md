# Year in Review

A yearly recap: one private page per member, an optional share card per member, and a public community
page. Everything is computed once per year by a generation run and frozen in jsonb, so web requests only
read stored data.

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

A version that changes several fields counts in each of their categories. Counts are distinct items,
not versions:

- `counts_by_user` returns `{user_id => {"all" => items, category => items, ...}}`;
- `totals` returns `{"all" | category => {"versions", "editors", "items"}}` for the community numbers.
