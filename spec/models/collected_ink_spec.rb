require "rails_helper"
require "active_record/testing/query_assertions"

describe CollectedInk do
  it "requires an associated user" do
    expect(subject).to_not be_valid
    expect(subject.errors).to include(:user)
  end

  it "requires an ink name" do
    expect(subject).to_not be_valid
    expect(subject.errors).to include(:ink_name)
  end

  it "requires a brand name" do
    expect(subject).to_not be_valid
    expect(subject.errors).to include(:brand_name)
  end

  it "rejects an implausible archived on date" do
    subject.archived_on = "72026-10-07"
    expect(subject).to_not be_valid
    expect(subject.errors).to include(:archived_on)
  end

  it "deletes all linked currently inked entries when deleting a model" do
    ink = create(:collected_ink)
    create_list(:currently_inked, 2, collected_ink: ink)
    expect { ink.destroy }.to change(CurrentlyInked, :count).by(-2)
  end

  describe "Year in Review share images" do
    include YearInReviewRecapData
    include RSpec::Rails::MinitestAssertionAdapter
    include ActiveRecord::Assertions::QueryAssertions

    let(:user) { create(:user) }
    let(:ink) { create(:collected_ink, user:) }
    let(:other_ink) { create(:collected_ink, user:) }

    def share_data(*inks)
      {
        "sections" => {
          "your_year" => [
            recap_card(
              "favourites",
              "ink" => recap_ink("Shown", "collected_ink_id" => inks.first.id)
            ),
            recap_card(
              "top_brand",
              "brand" => "Diamine",
              "collected_ink_id" => inks.first.id,
              "collected_ink_ids" => inks.map(&:id)
            )
          ]
        }
      }
    end

    def refreshed
      RefreshYearInReviewShareImages.jobs.map { |job| job["args"] }
    end

    let!(:published) do
      create(:year_in_review, user:, share_token: "Tok3n", share_data: share_data(ink, other_ink))
    end

    before do
      create(:year_in_review, user:, share_data: share_data(ink))
      Sidekiq::Worker.clear_all
    end

    it "renders the images of published recaps showing the ink again once it is private" do
      ink.update!(private: true)

      expect(refreshed).to eq([[published.id]])
    end

    it "renders them again once it is public again" do
      ink.update_columns(private: true)

      ink.update!(private: false)

      expect(refreshed).to eq([[published.id]])
    end

    it "renders them again once the ink is deleted" do
      ink.destroy!

      expect(refreshed).to eq([[published.id]])
    end

    it "finds the ink among a card's ink ids" do
      other_ink.destroy!

      expect(refreshed).to eq([[published.id]])
    end

    it "leaves them alone for an ink the share card does not show" do
      create(:collected_ink, user:).update!(private: true)

      expect(refreshed).to be_empty
    end

    it "leaves them alone for edits that do not change what the frozen share card shows" do
      ink.update!(
        ink_name: "Renamed",
        brand_name: "Other",
        color: "#000000",
        archived_on: Date.current
      )

      expect(refreshed).to be_empty
    end

    it "checks the member's recaps with one query" do
      assert_queries_match(/year_in_reviews/, count: 1) { ink.update!(private: true) }
    end
  end

  describe "tags" do
    it "adds new tags" do
      ink = create(:collected_ink)
      ink.tags_as_string = "one, two"
      expect do ink.save end.to change { Gutentag::Tag.count }.by(2)
    end

    it "strips out all empty spaces at the ends" do
      ink = create(:collected_ink)
      ink.tags_as_string = " one , two "
      ink.save
      expect(Gutentag::Tag.pluck(:name)).to match_array(%w[one two])
    end
  end

  describe "free-text limits" do
    let(:ink) { create(:collected_ink) }

    { comment: 20_000, private_comment: 20_000, maker: 1_000 }.each do |attribute, limit|
      it "accepts a #{attribute} of #{limit} characters" do
        expect(ink.update(attribute => "x" * limit)).to be(true)
      end

      it "rejects a #{attribute} of more than #{limit} characters" do
        expect(ink.update(attribute => "x" * (limit + 1))).to be(false)
        expect(ink.errors[attribute]).to eq(["is too long (maximum is #{limit} characters)"])
      end

      it "keeps an ink with an existing over-long #{attribute} saveable" do
        ink.update_column(attribute, "x" * (limit + 1))

        expect(ink.reload.update(used: true)).to be(true)
      end
    end
  end

  describe "comment" do
    let(:existing_ink) { create(:collected_ink, kind: "bottle", ink_name: "Syrah") }

    it "adds a comment for the new ink" do
      new_ink =
        CollectedInk.create!(
          user_id: existing_ink.user_id,
          brand_name: existing_ink.brand_name,
          line_name: existing_ink.line_name,
          ink_name: existing_ink.ink_name,
          kind: existing_ink.kind
        )
      expect(new_ink.comment).to eq("Bottle no. 2")
    end

    it "does not add a comment for another kind" do
      new_ink =
        CollectedInk.create!(
          user_id: existing_ink.user_id,
          brand_name: existing_ink.brand_name,
          line_name: existing_ink.line_name,
          ink_name: existing_ink.ink_name,
          kind: "sample"
        )
      expect(new_ink.comment).to be_blank
    end

    it "does not add a comment for a different user" do
      new_ink =
        CollectedInk.create!(
          user_id: create(:user).id,
          brand_name: existing_ink.brand_name,
          line_name: existing_ink.line_name,
          ink_name: existing_ink.ink_name
        )
      expect(new_ink.comment).to be_blank
    end

    it "adds a comment if the only difference is in the case" do
      new_ink =
        CollectedInk.create!(
          user_id: existing_ink.user_id,
          brand_name: existing_ink.brand_name.upcase,
          line_name: existing_ink.line_name,
          ink_name: existing_ink.ink_name,
          kind: existing_ink.kind
        )
      expect(new_ink.comment).to eq("Bottle no. 2")
    end

    it "adds a comment if the name gets changed to be a duplicate" do
      new_ink = create(:collected_ink, user: existing_ink.user, comment: "")
      new_ink.update!(
        brand_name: existing_ink.brand_name,
        line_name: existing_ink.line_name,
        ink_name: existing_ink.ink_name
      )
      expect(new_ink.comment).to eq("Bottle no. 2")
    end

    it "does not add a comment if there is already a comment" do
      new_ink =
        CollectedInk.create!(
          user_id: existing_ink.user_id,
          brand_name: existing_ink.brand_name,
          line_name: existing_ink.line_name,
          ink_name: existing_ink.ink_name,
          kind: existing_ink.kind,
          comment: "existing comment"
        )
      expect(new_ink.comment).to eq("existing comment")
    end
  end

  context "simplified fields" do
    let(:collected_ink) do
      CollectedInk.create!(
        user_id: create(:user).id,
        brand_name: "Sailor",
        line_name: "Jentle",
        ink_name: "Doyou"
      )
    end

    it "populates before save" do
      expect(collected_ink.simplified_brand_name).to eq("sailor")
      expect(collected_ink.simplified_line_name).to eq("jentle")
      expect(collected_ink.simplified_ink_name).to eq("doyou")
    end

    it "does not change the fields when validation fails" do
      collected_ink.brand_name = ""
      collected_ink.save
      expect(collected_ink.simplified_brand_name).to eq("sailor")
      expect(collected_ink.simplified_line_name).to eq("jentle")
      expect(collected_ink.simplified_ink_name).to eq("doyou")
    end
  end

  describe "#brand_count" do
    let(:user) { create(:user) }

    before(:each) do
      CollectedInk.delete_all
      CollectedInk.create!(user_id: user.id, brand_name: "Diamine", ink_name: "A")
      CollectedInk.create!(user_id: user.id, brand_name: "diamine", ink_name: "B")
      CollectedInk.create!(user_id: user.id, brand_name: "Sailor", ink_name: "C")
    end

    it "returns the number of unique brands" do
      expect(described_class.brand_count).to eq(2)
    end
  end

  describe "#to_csv" do
    let(:collected_ink) do
      create(
        :collected_ink,
        brand_name: "Robert Oster",
        line_name: "Signature",
        ink_name: "Fire & Ice",
        kind: "bottle",
        color: "#cdcdcd",
        tags_as_string: "one, two",
        created_at: Time.now
      )
    end
    let(:csv) do
      CSV.parse(CollectedInk.where(id: [collected_ink.id]).to_csv, headers: true, col_sep: ";")
    end
    let(:entry) { csv.first }

    it "has a header row" do
      expect(CollectedInk.none.to_csv).to eq(
        "Brand;Line;Name;Type;Color;Swabbed;Used;Comment;Private Comment;Private;Archived;Archived On;Usage;Tags;Date Added;Maker;Daily Usage;Last Usage\n"
      )
    end

    it "has the correct brand" do
      expect(entry["Brand"]).to eq("Robert Oster")
    end

    it "has the correct line" do
      expect(entry["Line"]).to eq("Signature")
    end

    it "has the correct name" do
      expect(entry["Name"]).to eq("Fire & Ice")
    end

    it "has the correct type" do
      expect(entry["Type"]).to eq("bottle")
    end

    it "has the correct color" do
      collected_ink.update(color: "#cdcdcd")
      expect(entry["Color"]).to eq("#cdcdcd")
    end

    it "has the correct value for swabbed" do
      collected_ink.update(swabbed: true)
      expect(entry["Swabbed"]).to eq("true")
    end

    it "has the correct value for used" do
      collected_ink.update(used: true)
      expect(entry["Used"]).to eq("true")
    end

    it "has the correct comment" do
      collected_ink.update(comment: "comment")
      expect(entry["Comment"]).to eq("comment")
    end

    it "has the correct value for archived" do
      collected_ink.update(archived_on: Date.today)
      expect(entry["Archived"]).to eq("true")
    end

    it "has the correct value for Usage" do
      CurrentlyInked.create!(
        collected_ink: collected_ink,
        collected_pen: create(:collected_pen, user: collected_ink.user),
        user: collected_ink.user
      )
      CurrentlyInked.create!(
        collected_ink: collected_ink,
        collected_pen: create(:collected_pen, user: collected_ink.user),
        user: collected_ink.user,
        archived_on: Date.today
      )
      expect(entry["Usage"]).to eq("2")
    end

    it "has the correct tags" do
      expect(entry["Tags"]).to eq("one, two")
    end

    it "has the correct value for Date Added" do
      expect(entry["Date Added"]).to eq(Time.now.to_date.to_s)
    end
  end

  describe "#color" do
    it "returns color if it is set even if cluster_color also set" do
      subject.color = "#aaa"
      subject.cluster_color = "#bbb"
      expect(subject.color).to eq("#aaa")
    end

    it "returns cluster color if color not set" do
      subject.color = ""
      subject.cluster_color = "#bbb"
      expect(subject.color).to eq("#bbb")
    end

    it "strips whitespace" do
      subject.color = " #aaa "
      expect(subject.read_attribute(:color)).to eq("#aaa")
    end

    it "treats nil as no color" do
      subject.color = nil
      expect(subject.read_attribute(:color)).to eq("")
    end

    it "accepts 3 and 6 digit hex colors in any case" do
      %w[#abc #ABCDEF #a1b2c3].each do |color|
        subject.color = color
        subject.valid?
        expect(subject.errors[:color]).to be_empty, color
      end
    end

    it "rejects values that only contain a hex color" do
      %w[#fff;zz #000;po #fff{}} #ffff fff #12345678 black].each do |color|
        subject.color = color
        subject.valid?
        expect(subject.errors[:color]).to be_present, color
      end
    end

    it "does not save the color if it is the same as the cluster color" do
      subject.cluster_color = "#aaa"
      subject.color = "#aaa"
      expect(subject.read_attribute(:color)).to eq("")
    end
  end
end
