require "rails_helper"

describe CleanUp::DeleteUser do
  it "deletes the user's year in review recaps along with the account" do
    user = create(:user)
    create(:year_in_review, user:)
    create(:year_in_review, user:)
    other = create(:year_in_review)

    described_class.new.perform(user.id)

    expect(User.exists?(user.id)).to be(false)
    expect(YearInReview.all).to eq([other])
    expect(YearInReviewCohort.count).to eq(3)
  end

  it "does nothing for a user that no longer exists" do
    expect { described_class.new.perform(-1) }.not_to raise_error
  end
end
