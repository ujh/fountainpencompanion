require "rails_helper"

describe YearInReview::Tip do
  let(:cluster_values) do
    { macro_cluster_id: 12, brand_cluster_id: 3, ink: "Diamine Oxblood", fills: 2 }
  end
  let(:sample_values) do
    {
      "usage_logging" => {
        pen: "Lamy Safari",
        fills: 4
      },
      "tags" => {
        inks: 25
      },
      "write_description" => cluster_values,
      "submit_review" => cluster_values,
      "fix_ink_data" => cluster_values
    }
  end

  def sample(key) = described_class.build(key, sample_values.fetch(key, {}))

  it "has a lane, a re-check, copy and working links for every tip" do
    described_class::DEFINITIONS.each_key do |key|
      tip = sample(key)

      expect(described_class::LANES).to include(tip.lane)
      expect([nil, *YearInReview::FeatureUse.checks]).to include(tip.check)
      expect(tip.title).to be_present
      expect(tip.text).not_to include("%{")
      expect(tip.links).not_to be_empty
      tip.links.each do |link|
        expect(link.label).to be_present
        expect(Rails.application.routes.recognize_path(link.path)).to be_present
      end
    end
  end

  it "links to no admin page and no import" do
    paths = described_class::DEFINITIONS.keys.flat_map { |key| sample(key).links.map(&:path) }

    expect(paths).not_to include(a_string_matching(%r{\A/admins}))
    expect(paths).not_to include(a_string_matching(/import/))
  end

  it "fills the member's values into the copy and links" do
    tip = sample("write_description")

    expect(tip.text).to start_with("Diamine Oxblood doesn't have a description yet.")
    expect(tip.links.map(&:path)).to eq(%w[/brands/3/inks/12/edit /descriptions/my_missing])
  end

  it "offers the CSV downloads" do
    expect(sample("csv_export").links.map(&:path)).to eq(
      %w[/collected_inks.csv /collected_pens.csv /currently_inked.csv]
    )
  end

  it "stores key, lane, values and check with string keys and reads them back" do
    stored = JSON.parse(sample("tags").to_json)

    expect(stored).to eq(
      "key" => "tags",
      "lane" => "collection",
      "values" => {
        "inks" => 25
      },
      "check" => "tags"
    )
    expect(described_class.from_stored(stored).as_json).to eq(stored)
  end

  it "reads no tip from a key it does not know" do
    expect(described_class.from_stored("key" => "retired", "values" => {})).to be_nil
  end
end
