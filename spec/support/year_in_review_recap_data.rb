module YearInReviewRecapData
  def recap_card(type, values = {})
    { "type" => type, "values" => values }
  end

  def recap_ink(name, **attributes)
    { "name" => name, "collected_ink_id" => 1, "macro_cluster_id" => 2, "hex" => "#123456" }.merge(
      attributes.stringify_keys
    )
  end

  def recap_pen(name, **attributes)
    { "name" => name, "collected_pen_id" => 3 }.merge(attributes.stringify_keys)
  end

  def every_card_sections
    {
      "your_year" => [
        recap_card("intro", "member_since" => 2017, "member_year" => 9, "new_member" => false),
        recap_card(
          "days_with_ink",
          "days" => 1234,
          "by_month" => [31, 0, 5, 1, 2, 3, 4, 5, 6, 7, 8, 9]
        ),
        recap_card(
          "fills",
          "fills" => 2345,
          "refills" => 38,
          "unique_pairs" => 54,
          "inks" => 37,
          "pens" => 36
        ),
        recap_card(
          "favourites",
          "ink" => recap_ink("Favourite Ink", "fills" => 7),
          "pen" => recap_pen("Busiest Pen", "fills" => 8)
        ),
        recap_card(
          "writing_days",
          "days" => 358,
          "longest_streak" => 79,
          "records" => 1279,
          "top_pairing" => {
            "ink" => recap_ink("Pairing Ink"),
            "pen" => recap_pen("Pairing Pen"),
            "days" => 174
          }
        ),
        recap_card(
          "finished_and_retired",
          "samples_finished" => 35,
          "bottles_retired" => 4,
          "other_inks_retired" => 2,
          "pens_rehomed" => 3,
          "pens_cleaned" => 52
        ),
        recap_card("suggester", "runs" => 6)
      ],
      "collection" => [
        recap_card(
          "collection",
          "inks" => 1176,
          "inks_by_kind" => {
            "bottle" => 1105,
            "sample" => 40,
            "cartridge" => 31
          },
          "pens" => 90
        ),
        recap_card(
          "added",
          "inks" => 12,
          "inks_by_kind" => {
            "swab" => 2,
            "other" => 10
          },
          "pens" => 21
        ),
        recap_card(
          "catalogued_so_far",
          "inks" => 30,
          "inks_by_kind" => {
            "bottle" => 30
          },
          "pens" => 5
        ),
        recap_card(
          "palette",
          "swatches" => [
            { "hex" => "#f25957", "collected_ink_id" => 4 },
            { "hex" => "#2b672c", "collected_ink_id" => 5 }
          ],
          "families" => [
            { "family" => "blue", "share" => 0.2414 },
            { "family" => "green", "share" => 0.1839 }
          ],
          "family_count" => 11,
          "coloured_inks" => 174
        ),
        recap_card(
          "top_brand",
          "brand" => "Top Brand Inc",
          "inks" => 41,
          "total_inks" => 63,
          "brands" => 14,
          "collected_ink_id" => 6
        ),
        recap_card(
          "inks_in_community",
          "most_shared" => recap_ink("Shared Ink", "owners" => 1996),
          "rarest" => recap_ink("Rare Ink", "owners" => 1)
        ),
        recap_card(
          "pens",
          "pens" => 90,
          "brands" => 34,
          "nib_mix" => {
            "fine" => 18,
            "special" => 3
          }
        ),
        recap_card("nib_mix", "nib_mix" => { "extra_fine" => 2, "broad" => 1 }),
        recap_card(
          "pens_in_community",
          "most_shared" => {
            "name" => "Popular Model",
            "owners" => 2194,
            "kind" => "model",
            "pens_model_id" => 7,
            "collected_pen_id" => 8
          },
          "rarest" => {
            "name" => "Lonely Model",
            "owners" => 1,
            "kind" => "model",
            "pens_model_id" => 9,
            "collected_pen_id" => 10
          }
        ),
        recap_card(
          "still_with_you",
          "item" => "ink",
          "since" => "2017-06-03",
          **recap_ink("Oldest Ink")
        ),
        recap_card("milestone", "count" => 1000, "ink" => recap_ink("Milestone Ink"))
      ],
      "contributions" => [
        recap_card(
          "reviews",
          "submitted" => 10,
          "added" => 9,
          "inks" => 8,
          "first_review_inks" => 2,
          "loves_received" => 5
        ),
        recap_card(
          "catalogue",
          "ink_descriptions" => 9,
          "first_ink_descriptions" => 7,
          "brand_descriptions" => 1,
          "first_brand_descriptions" => 1,
          "name_fixes" => 3,
          "colour_cleanups" => 5,
          "items" => 18,
          "reach" => 1156
        ),
        recap_card(
          "first_on_fpc",
          "inks" => 4,
          "members_since" => 37,
          "examples" => [recap_ink("First Ink", "members_since" => 30)]
        ),
        recap_card("loves_and_reports", "loves_given" => 11, "error_reports" => 2),
        recap_card("contributor", "members" => 1274)
      ],
      "rankings" => [
        recap_card("ranking", "metric" => "fills", "bucket" => 10),
        recap_card("ranking", "metric" => "distinct_inks_filled", "bucket" => 25),
        recap_card("ranking", "metric" => "usage_days", "bucket" => 1)
      ]
    }
  end

  def recap_data(year: 2025, sections: every_card_sections, discover: [])
    {
      "schema_version" => 1,
      "year" => year,
      "member_since" => "2017-03-01",
      "new_member" => false,
      "activity_profile" => "P1",
      "sections" => sections,
      "discover" => discover
    }
  end
end
