require "rails_helper"

describe InkReviewSubmission do
  it "fails validation if the url is missing" do
    expect(subject).not_to be_valid
    expect(subject.errors).to include(:url)
  end

  it "fails validation if the user association is missing" do
    expect(subject).not_to be_valid
    expect(subject.errors).to include(:user)
  end

  it "fails validation if the macro cluster association is missing" do
    expect(subject).not_to be_valid
    expect(subject.errors).to include(:macro_cluster)
  end

  it "fails if user has submitted url to cluster already" do
    existing_submission = create(:ink_review_submission)
    submission =
      described_class.new(
        url: existing_submission.url,
        user: existing_submission.user,
        macro_cluster: existing_submission.macro_cluster
      )
    expect(submission).not_to be_valid
    expect(submission.errors).to include(:url)
  end

  it "does not fail if user has submitted url to other cluster" do
    existing_submission = create(:ink_review_submission)
    submission =
      described_class.new(
        url: existing_submission.url,
        user: existing_submission.user,
        macro_cluster: create(:macro_cluster)
      )
    expect(submission).to be_valid
  end

  it "does not fail if other user has submitted url to cluster" do
    existing_submission = create(:ink_review_submission)
    submission =
      described_class.new(
        url: existing_submission.url,
        user: create(:user),
        macro_cluster: existing_submission.macro_cluster
      )
    expect(submission).to be_valid
  end

  describe "Instagram URL validation" do
    %w[
      https://instagram.com/p/abc123
      https://www.instagram.com/p/abc123
      https://m.instagram.com/p/abc123
      http://instagram.com/reel/abc123
      https://INSTAGRAM.COM/p/abc123
    ].each do |instagram_url|
      it "rejects #{instagram_url}" do
        submission = build(:ink_review_submission, url: instagram_url)
        expect(submission).not_to be_valid
        expect(submission.errors[:url].first).to include("Instagram URLs are not supported")
      end
    end

    %w[
      https://example.com/review
      https://youtube.com/watch?v=abc
      https://notinstagram.com/p/abc
    ].each do |valid_url|
      it "allows #{valid_url}" do
        submission = build(:ink_review_submission, url: valid_url)
        expect(submission).to be_valid
      end
    end
  end

  describe ".automatic and .by_people" do
    let(:admin) { create(:user, :admin) }
    let(:member) { create(:user) }

    def submission(user:, created_at:, extra_data: {})
      create(:ink_review_submission, user:, created_at:, extra_data:)
    end

    it "treats a submission with an explanation as automatic" do
      keyed =
        submission(user: member, created_at: Time.utc(2026, 3, 1), extra_data: { explanation: "x" })

      expect(described_class.automatic).to eq([keyed])
      expect(described_class.by_people).to be_empty
    end

    it "treats a submission whose explanation is null as automatic" do
      keyed =
        submission(user: admin, created_at: Time.utc(2026, 3, 1), extra_data: { explanation: nil })

      expect(keyed.reload.extra_data).to eq("explanation" => nil)
      expect(described_class.automatic).to eq([keyed])
      expect(described_class.by_people).to be_empty
    end

    it "treats an admin submission without a key from before the key existed as automatic" do
      old = submission(user: admin, created_at: Time.utc(2023, 6, 1))

      expect(described_class.automatic).to eq([old])
      expect(described_class.by_people).to be_empty
    end

    it "treats an admin submission without a key from after the key existed as by people" do
      recent = submission(user: admin, created_at: Time.utc(2026, 6, 1))

      expect(described_class.automatic).to be_empty
      expect(described_class.by_people).to eq([recent])
    end

    it "switches admin submissions without a key to people at the moment the key was added" do
      before_key = submission(user: admin, created_at: Time.utc(2025, 5, 24, 15, 2, 7))
      at_key =
        create(
          :ink_review_submission,
          user: admin,
          macro_cluster: before_key.macro_cluster,
          url: "http://example.com/other",
          created_at: Time.utc(2025, 5, 24, 15, 2, 8)
        )

      expect(described_class.automatic).to eq([before_key])
      expect(described_class.by_people).to eq([at_key])
    end

    it "treats a non-admin submission without a key from before the key existed as by people" do
      old = submission(user: member, created_at: Time.utc(2023, 6, 1))

      expect(described_class.automatic).to be_empty
      expect(described_class.by_people).to eq([old])
    end

    it "treats a submission of a former admin by today's admin flag" do
      former_admin = create(:user)
      old = submission(user: former_admin, created_at: Time.utc(2023, 6, 1))
      former_admin.update_column(:admin, true)

      expect { former_admin.update_column(:admin, false) }.to change {
        described_class.by_people.to_a
      }.from([]).to([old])
    end

    it "splits every submission into exactly one of the two scopes, NULL columns included" do
      null_admin = create(:user).tap { |user| user.update_column(:admin, nil) }
      rows = [
        submission(
          user: member,
          created_at: Time.utc(2026, 3, 1),
          extra_data: {
            explanation: "x"
          }
        ),
        submission(user: admin, created_at: Time.utc(2026, 3, 1), extra_data: { explanation: nil }),
        submission(user: admin, created_at: Time.utc(2023, 6, 1)),
        submission(user: admin, created_at: Time.utc(2026, 6, 1)),
        submission(user: member, created_at: Time.utc(2023, 6, 1)),
        submission(user: null_admin, created_at: Time.utc(2023, 6, 1)),
        submission(user: admin, created_at: Time.utc(2026, 7, 1)).tap do |row|
          row.update_column(:extra_data, nil)
        end,
        submission(user: admin, created_at: Time.utc(2023, 7, 1)).tap do |row|
          row.update_column(:extra_data, nil)
        end
      ]

      automatic = described_class.automatic.pluck(:id)
      by_people = described_class.by_people.pluck(:id)

      expect(automatic & by_people).to be_empty
      expect(automatic + by_people).to match_array(rows.map(&:id))
      expect(by_people).to match_array([rows[3], rows[4], rows[5], rows[6]].map(&:id))
    end

    it "composes with a join on users" do
      keyless = submission(user: admin, created_at: Time.utc(2026, 6, 1))

      expect(described_class.joins(:user).where(users: { spam: false }).by_people).to eq([keyless])
    end
  end
end
