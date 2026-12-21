module YearInReviewCommunityData
  def community_ink(name, id, hex, **values)
    { "name" => name, "macro_cluster_id" => id, "hex" => hex }.merge(values.stringify_keys)
  end

  def community_data(ink_ids: [9_001, 9_002, 9_003], brand_id: 9_101, pen_id: 9_201)
    {
      "hero" => {
        "active_members" => 2712,
        "fills" => 43_908,
        "distinct_inks_filled" => 5416
      },
      "numbers" => {
        "fills" => {
          "count" => 43_908,
          "members" => 1409
        },
        "usage_records" => {
          "count" => 142_366,
          "members" => 574
        },
        "inks_added" => {
          "count" => 120_147,
          "members" => 2234
        },
        "pens_added" => {
          "count" => 31_869,
          "members" => 1934
        },
        "samples_finished" => {
          "count" => 4473,
          "members" => 522
        },
        "pens_rehomed" => {
          "count" => 3668,
          "members" => 619
        },
        "new_members" => {
          "count" => 1568,
          "members" => 1568
        }
      },
      "top_inks" => [
        community_ink("Grape Ink", ink_ids[0], "#9a1c76", members: 189, fills: 276),
        community_ink("Sky Ink", ink_ids[1], "#1b75d9", members: 184, fills: 348),
        community_ink("Copper Ink", ink_ids[2], "#9d491e", members: 170, fills: 256)
      ],
      "most_added_inks" => [
        community_ink("Grape Ink", ink_ids[0], "#9a1c76", members: 345),
        community_ink("Iced Coffee Ink", ink_ids[2], "#957e73", members: 204)
      ],
      "rising_inks" => [
        community_ink("Grape Ink", ink_ids[0], "#9a1c76", members: 189, previous_members: 101),
        community_ink("Teal Ink", ink_ids[1], "#1f5f6b", members: 67, previous_members: 14)
      ],
      "breakout_inks" => [
        community_ink(
          "Iced Coffee Ink",
          ink_ids[2],
          "#957e73",
          owners: 204,
          first_added_on: "2025-04-10"
        ),
        {
          "release_line" => "Advent Line 2025",
          "ink_count" => 25,
          "owners" => 96,
          "median_owners" => 83,
          "hexes" => %w[#186a83 #4f2799 #564030],
          "first_added_on" => "2025-09-25"
        }
      ],
      "colours" => {
        "families" => [
          { "family" => "blue", "share" => 0.256, "fills" => 10_635, "members" => 1119 },
          { "family" => "purple", "share" => 0.118, "fills" => 4901, "members" => 925 },
          { "family" => "yellow", "share" => 0.0119, "fills" => 494, "members" => 259 }
        ],
        "swatches" => [
          community_ink("Grape Ink", ink_ids[0], "#9a1c76"),
          community_ink("Sky Ink", ink_ids[1], "#1b75d9")
        ]
      },
      "brands" => {
        "top" => [
          {
            "name" => "Big Brand",
            "brand_cluster_id" => brand_id,
            "fills" => 8192,
            "members" => 977,
            "share" => 0.1969
          }
        ],
        "long_tail" => {
          "share" => 0.4207,
          "brands_filled" => 294
        }
      },
      "pens" => {
        "top_models" => [
          { "name" => "Demo Pen", "pens_model_id" => pen_id, "members" => 418, "fills" => 1371 }
        ],
        "model_coverage" => 0.4939
      },
      "rhythm" => {
        "fills" => {
          "busiest" => "Sunday",
          "shares" => {
            "Monday" => 0.1455,
            "Tuesday" => 0.1376,
            "Wednesday" => 0.1453,
            "Thursday" => 0.1294,
            "Friday" => 0.1329,
            "Saturday" => 0.1488,
            "Sunday" => 0.1605
          }
        },
        "usage" => {
          "busiest" => "Monday",
          "shares" => {
            "Monday" => 0.158,
            "Sunday" => 0.1352
          }
        },
        "first_of_month" => {
          "share" => 0.0578,
          "fills" => 2536,
          "members" => 640
        }
      },
      "built_by_the_community" => {
        "contributors" => {
          "count" => 181,
          "members" => 181
        },
        "review_submissions" => {
          "count" => 2142,
          "members" => 55
        },
        "approved_reviews" => {
          "count" => 2008,
          "members" => 47
        },
        "first_reviews_of_an_ink" => {
          "count" => 452,
          "members" => 32
        },
        "first_on_fpc" => {
          "count" => 2486,
          "members" => 510
        },
        "loves_given" => {
          "count" => 312,
          "members" => 41
        },
        "error_reports" => {
          "count" => 27,
          "members" => 12
        },
        "catalogue_edits" => {
          "all" => {
            "items" => 822,
            "editors" => 151,
            "versions" => 934
          },
          "first_ink_descriptions" => {
            "items" => 704,
            "editors" => 131,
            "versions" => 705
          },
          "name_fixes" => {
            "items" => 64,
            "editors" => 12,
            "versions" => 70
          }
        }
      },
      "trends" => {
        "years" => [2021, 2022, 2023, 2024, 2025],
        "series" => {
          "fills" => [25_605, 30_577, 38_609, 43_526, 43_908],
          "catalogue_edits" => [nil, nil, 910, 1355, 934],
          "inks_first_on_fpc" => [1740, 1578, 1933, 1942, 2486]
        },
        "colour_shares" => [
          { "family" => "blue", "shares" => [0.286, 0.2778, 0.2575, 0.2517, 0.256] },
          { "family" => "brown", "shares" => [nil, 0.0782, 0.0866, 0.0948, 0.1029] }
        ],
        "rising_colour" => {
          "family" => "brown",
          "share" => 0.1029,
          "previous_share" => 0.0948,
          "change" => 0.0081
        },
        "note" => "based on data still in FPC"
      }
    }
  end
end
