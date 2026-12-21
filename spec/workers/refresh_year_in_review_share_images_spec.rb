require "rails_helper"

describe RefreshYearInReviewShareImages do
  it "stores the images of the recap" do
    recap = create(:year_in_review, share_token: "Tok3n")
    operation = instance_double(YearInReview::StoreShareImages, perform: true)
    allow(YearInReview::StoreShareImages).to receive(:new).with(recap).and_return(operation)

    described_class.new.perform(recap.id)

    expect(operation).to have_received(:perform)
    expect(described_class.jobs).to be_empty
  end

  it "runs again when the recap changed while it rendered, so the images follow the latest state" do
    recap = create(:year_in_review, share_token: "Tok3n")
    allow(YearInReview::StoreShareImages).to receive(:new).and_return(
      instance_double(YearInReview::StoreShareImages, perform: false)
    )

    described_class.new.perform(recap.id)
    expect(described_class.jobs.sole["args"]).to eq([recap.id, 2])

    described_class.drain

    expect(YearInReview::StoreShareImages).to have_received(:new).exactly(
      described_class::MAX_ATTEMPTS
    ).times
  end

  it "stops after the last attempt and reports it, instead of running forever" do
    recap = create(:year_in_review, share_token: "Tok3n")
    allow(YearInReview::StoreShareImages).to receive(:new).and_return(
      instance_double(YearInReview::StoreShareImages, perform: false)
    )
    allow(Honeybadger).to receive(:notify)

    described_class.new.perform(recap.id, described_class::MAX_ATTEMPTS)

    expect(described_class.jobs).to be_empty
    expect(Honeybadger).to have_received(:notify).with(
      "Year in Review share images not stored after 5 attempts",
      hash_including(
        error_class: "YearInReviewShareImagesNotStored",
        context: {
          recap_id: recap.id
        }
      )
    )
  end

  it "does nothing for a recap that is gone" do
    allow(YearInReview::StoreShareImages).to receive(:new)

    described_class.new.perform(0)

    expect(YearInReview::StoreShareImages).not_to have_received(:new)
  end

  it "runs on the low queue" do
    described_class.perform_async(1)

    expect(described_class.jobs.sole["queue"]).to eq("low")
  end
end
