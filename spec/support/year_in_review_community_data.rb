module YearInReviewCommunityData
  def community_ink(name, id, hex, **values)
    { "name" => name, "macro_cluster_id" => id, "hex" => hex }.merge(values.stringify_keys)
  end

  def community_data(ink_ids: [9_001, 9_002, 9_003])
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
        "inks_added" => {
          "count" => 120_147,
          "members" => 2234
        },
        "pens_added" => {
          "count" => 31_869,
          "members" => 1934
        }
      },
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
        ]
      },
      "built_by_the_community" => {
        "contributors" => {
          "count" => 181,
          "members" => 181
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
      }
    }
  end
end
