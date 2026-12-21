require "rails_helper"

describe YearInReview::Announcement do
  include YearInReviewCommunityData

  let(:image_url) do
    "https://fpc.nyc3.cdn.digitaloceanspaces.com/year-in-review/2026/community-abc.png"
  end
  let(:cohort) { create(:year_in_review_cohort, year: 2026, community: community_data) }

  def announcement(cohort = self.cohort)
    described_class.new(cohort, image_url:)
  end

  def html(cohort = self.cohort)
    Nokogiri.HTML(BlogPostFormatter.render(announcement(cohort).body).to_s)
  end

  it "titles the post with the year" do
    expect(announcement.title).to eq("FPC 2026 in ink: the community's Year in Review")
  end

  it "links every member to their own recap right after the intro, then shows the community image as the post's link preview image" do
    paragraphs = announcement.body.split("\n\n")

    expect(paragraphs.second).to eq(
      "**[See your own 2026 in ink](http://example.com/year_in_review/2026)** and share it with " \
        "a link of your own."
    )
    expect(paragraphs.third).to eq(
      "![FPC 2026 in ink: the community's Year in Review](#{image_url})"
    )
    expect(BlogPost.new(body: announcement.body).first_image).to eq(image_url)
    image = html.at_css("img")
    expect(image["src"]).to eq(image_url)
    expect(image["alt"]).to eq("FPC 2026 in ink: the community's Year in Review")
  end

  it "starts with prose, from which the unread banner, the post's description and the feed cut their excerpt" do
    expect(announcement.body).to start_with(
      "The Year in Review 2026 is here: a look back at the community's year in ink on Fountain " \
        "Pen Companion"
    )
  end

  it "has the headline numbers, what was added, the three ink lists, the leading colour family and counts of what members built" do
    document = html

    expect(document.css("p").map { _1.text.squish }).to include(
      "In 2026, 2,712 members were busy on FPC and logged 43,908 fills with 5,416 different inks.",
      "Members added 120,147 inks and 31,869 pens to their collections.",
      "All three lists count the members who added an ink to their collection in 2026.",
      "Inks already on FPC before 2026 that many more members added than in 2025:",
      "Inks new to FPC in 2026:",
      "Blue was the leading colour family, with 25.6% of fills.",
      "The strip across the top of the image shows every colour family, each as wide as its share of fills."
    )
    expect(document.css("h2").map(&:text)).to eq(
      ["Inks of the year", "Colours", "Built by the community"]
    )
    expect(document.css("h3").map(&:text)).to eq(
      ["Most added", "Biggest climbers", "Best newcomers"]
    )
    lists = document.css("ul").map { |list| list.css("li").map { _1.text.squish } }
    expect(lists).to eq(
      [
        ["Grape Ink, added by 345 members", "Iced Coffee Ink, added by 204 members"],
        ["Grape Ink: 101 → 189 members", "Teal Ink: 14 → 67 members"],
        [
          "Iced Coffee Ink, added by 204 members",
          "Advent Line 2025: 25 inks, each added by about 83 members"
        ],
        [
          "181 members made FPC better: reviews, ink and brand pages, loves and problem reports",
          "2,008 reviews added to ink pages by 47 members",
          "452 inks got their very first review",
          "2,486 inks were added to FPC for the first time, by 510 members",
          "312 loves for helpful reviews, from 41 members",
          "27 problems reported by 12 members",
          "822 ink and brand pages improved by 151 members"
        ]
      ]
    )
    expect(document.text).not_to include("review submissions", "filled by")
  end

  it "links over https where the app forces it" do
    allow(Rails.application.config).to receive(:force_ssl).and_return(true)

    expect(html.css("a").map { _1["href"] }).to eq(%w[https://example.com/year_in_review/2026])
  end

  it "shows ink names as they are, without markdown or HTML from them" do
    community = community_data
    community["most_added_inks"][0][
      "name"
    ] = "*Bold* [link](http://evil.example) <b>x</b> #1 \\ _y_"
    community["most_added_inks"][1]["name"] = "1. Listed"

    document = html(cohort.tap { _1.update!(community:) })

    expect(document.css("ul").first.css("li").map(&:text)).to eq(
      [
        "*Bold* [link](http://evil.example) <b>x</b> #1 \\ _y_, added by 345 members",
        "1. Listed, added by 204 members"
      ]
    )
    expect(document.css("a").map(&:text)).not_to include("link")
    expect(document.css("b, em, ol")).to be_empty
  end

  it "lists at most the top five of each" do
    community = community_data
    inks =
      (1..7).map do |rank|
        { "name" => "Ink #{rank}", "members" => 10 - rank, "owners" => 10 - rank }
      end
    community["most_added_inks"] = inks
    community["rising_inks"] = inks
    community["breakout_inks"] = inks

    lists = html(cohort.tap { _1.update!(community:) }).css("ul").first(3)

    expect(lists.map { _1.css("li").size }).to eq([5, 5, 5])
  end

  it "names no member" do
    member = create(:user, name: "Ink Fan", email: "fan@example.com")
    create(:year_in_review, cohort:, user: member)

    expect(announcement.body).not_to include("Ink Fan", "fan@example.com")
  end

  it "leaves out what the community did not store" do
    empty = create(:year_in_review_cohort, year: 2027, community: {})

    document = html(empty)

    expect(document.css("h2, h3")).to be_empty
    expect(document.css("ul")).to be_empty
    expect(document.css("a").map(&:text)).to eq(["See your own 2027 in ink"])
    expect(document.text).not_to match(/\b0\b/)
  end
end
