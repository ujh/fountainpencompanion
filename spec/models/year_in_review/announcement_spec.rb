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

  it "shows the community image after the intro and makes it the post's link preview image" do
    body = announcement.body

    expect(body.split("\n\n").second).to eq(
      "![FPC 2026 in ink: the community's Year in Review](#{image_url})"
    )
    expect(BlogPost.new(body:).first_image).to eq(image_url)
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

  it "has the headline numbers, what was added, the image's inks, the most filled inks, the leading colour family and counts of what members built" do
    document = html

    expect(document.css("p").map { _1.text.squish }).to include(
      "In 2026, 2,712 members were busy on FPC and logged 43,908 fills with 5,416 different inks.",
      "Members added 120,147 inks and 31,869 pens to their collections.",
      "The inks on the image are counted by the members who added them to their collection in 2026:",
      "Most added: Grape Ink, added by 345 members.",
      "Biggest climber: Teal Ink. Already on FPC before 2026, it was added by 67 members this year, up from 14 in 2025: no other ink gained as many.",
      "Best newcomer: Iced Coffee Ink. New to FPC in April 2025, it was added by 204 members: more than any other new ink.",
      "Counted by fills instead, the most filled ink of 2026 is Grape Ink, filled by 189 members.",
      "The strip across the top of the image shows every colour family, each as wide as its share of fills.",
      "The rest of the top 3:",
      "Blue was the leading colour family, with 25.6% of fills."
    )
    expect(document.css("p strong").map(&:text)).to eq(
      [
        "Most added: Grape Ink",
        "Biggest climber: Teal Ink.",
        "Best newcomer: Iced Coffee Ink.",
        "Grape Ink"
      ]
    )
    expect(document.css("h2").map(&:text)).to eq(
      ["Inks of the year", "Built by the community", "Your own year"]
    )
    lists = document.css("ul").map { |list| list.css("li").map { _1.text.squish } }
    expect(lists).to eq(
      [
        ["Sky Ink, filled by 184 members", "Copper Ink, filled by 170 members"],
        [
          "181 members made FPC better: reviews, ink and brand pages, loves and problem reports",
          "2,142 review submissions from 55 members",
          "2,008 reviews added to ink pages, submitted by 47 members",
          "452 inks got their very first review",
          "2,486 inks were added to FPC for the first time, by 510 members",
          "312 loves for helpful reviews, from 41 members",
          "27 problems reported by 12 members",
          "822 ink and brand pages improved by 151 members"
        ]
      ]
    )
  end

  it "links every member to their own recap and to the community page with absolute URLs" do
    links = html.css("a").map { |link| [link.text, link["href"]] }

    expect(links).to eq(
      [
        ["see your 2026 in ink", "http://example.com/year_in_review/2026"],
        ["FPC 2026 in ink", "http://example.com/year_in_review/2026/community"]
      ]
    )
  end

  it "links over https where the app forces it" do
    allow(Rails.application.config).to receive(:force_ssl).and_return(true)

    expect(html.css("a").map { _1["href"] }).to eq(
      %w[https://example.com/year_in_review/2026 https://example.com/year_in_review/2026/community]
    )
  end

  it "shows ink names as they are, without markdown or HTML from them" do
    community = community_data
    community["most_added_inks"][0][
      "name"
    ] = "*Bold* [link](http://evil.example) <b>x</b> #1 \\ _y_"
    community["top_inks"][1]["name"] = "1. Listed"

    document = html(cohort.tap { _1.update!(community:) })

    expect(document.at_css("p strong").text).to eq(
      "Most added: *Bold* [link](http://evil.example) <b>x</b> #1 \\ _y_"
    )
    expect(document.css("a").map(&:text)).not_to include("link")
    expect(document.css("b, em")).to be_empty
    expect(document.css("ol")).to be_empty
    expect(document.css("ul").first.css("li").first.text).to eq("1. Listed, filled by 184 members")
  end

  it "names a release line as the best newcomer by its line" do
    community = community_data
    community["breakout_inks"] = community["breakout_inks"].reverse

    paragraphs = html(cohort.tap { _1.update!(community:) }).css("p").map { _1.text.squish }

    expect(paragraphs).to include(
      "Best newcomer: Advent Line 2025. 25 inks of this line were new to FPC in 2026, each " \
        "added by about 83 members."
    )
  end

  it "explains the image's inks only when there are some" do
    community = community_data.except("most_added_inks", "rising_inks", "breakout_inks")

    text = html(cohort.tap { _1.update!(community:) }).text

    expect(text).to include("the most filled ink of 2026 is Grape Ink")
    expect(text).not_to include("Most added", "Biggest climber", "Best newcomer", "on the image")
  end

  it "lists at most the top five inks" do
    community = community_data
    community["top_inks"] = (1..7).map do |rank|
      { "name" => "Ink #{rank}", "members" => 10 - rank }
    end

    document = html(cohort.tap { _1.update!(community:) })

    expect(document.css("p").map { _1.text.squish }).to include("The rest of the top 5:")
    expect(document.css("ul").first.css("li").map { _1.text.squish }).to eq(
      [
        "Ink 2, filled by 8 members",
        "Ink 3, filled by 7 members",
        "Ink 4, filled by 6 members",
        "Ink 5, filled by 5 members"
      ]
    )
  end

  it "names no ink of the year when the first stored ink is malformed, as the card and the page do" do
    community = community_data
    community["top_inks"][0] = "broken"

    document = html(cohort.tap { _1.update!(community:) })

    expect(document.text).not_to include("Sky Ink")
    expect(document.css("p").map { _1.text.squish }).to include(
      "Blue was the leading colour family, with 25.6% of fills."
    )
  end

  it "names no member" do
    member = create(:user, name: "Ink Fan", email: "fan@example.com")
    create(:year_in_review, cohort:, user: member)

    expect(announcement.body).not_to include("Ink Fan", "fan@example.com")
  end

  it "leaves out what the community did not store" do
    empty = create(:year_in_review_cohort, year: 2027, community: {})

    document = html(empty)

    expect(document.css("h2").map(&:text)).to eq(["Your own year"])
    expect(document.css("ul")).to be_empty
    expect(document.text).not_to match(/\b0\b/)
  end
end
