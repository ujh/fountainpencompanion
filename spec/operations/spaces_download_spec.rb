require "rails_helper"

describe SpacesDownload do
  let(:client) do
    Aws::S3::Client.new(stub_responses: true, request_checksum_calculation: "when_required")
  end

  it "reads the object from the fpc bucket" do
    client.stub_responses(:get_object, { body: "PNG" })

    expect(described_class.new(key: "a.png", client:).perform).to eq("PNG")
    expect(client.api_requests.sole[:params]).to include(bucket: "fpc", key: "a.png")
  end

  it "is nil when the object is gone" do
    client.stub_responses(:get_object, "NoSuchKey")

    expect(described_class.new(key: "a.png", client:).perform).to be_nil
  end

  it "fails on other errors" do
    client.stub_responses(:get_object, "AccessDenied")

    expect { described_class.new(key: "a.png", client:).perform }.to raise_error(
      Aws::S3::Errors::AccessDenied
    )
  end

  it "waits only briefly by default, as a web request waits for it" do
    allow(SpacesUpload).to receive(:default_client).and_return(client)

    described_class.new(key: "a.png")

    expect(SpacesUpload).to have_received(:default_client).with(
      ENV,
      { http_open_timeout: 2, http_read_timeout: 5, retry_limit: 1 }
    )
  end
end
