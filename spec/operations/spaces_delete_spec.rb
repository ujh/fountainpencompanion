require "rails_helper"

describe SpacesDelete do
  let(:client) do
    Aws::S3::Client.new(stub_responses: true, request_checksum_calculation: "when_required")
  end

  it "deletes each object once from the fpc bucket" do
    described_class.new(keys: %w[a.png b.png a.png], client:).perform

    expect(client.api_requests.map { [_1[:operation_name], _1[:params]] }).to eq(
      [
        [:delete_object, { bucket: "fpc", key: "a.png" }],
        [:delete_object, { bucket: "fpc", key: "b.png" }]
      ]
    )
  end

  it "deletes from the bucket it is given" do
    described_class.new(keys: %w[a.png], client:, bucket: "dev-bucket").perform

    expect(client.api_requests.sole[:params]).to eq(bucket: "dev-bucket", key: "a.png")
  end

  it "fails when the bucket refuses" do
    client.stub_responses(:delete_object, "AccessDenied")

    expect { described_class.new(keys: %w[a.png], client:).perform }.to raise_error(
      Aws::S3::Errors::AccessDenied
    )
  end

  it "uses the Spaces client by default" do
    objects = stub_spaces
    objects["a.png"] = "PNG"

    described_class.new(keys: %w[a.png]).perform

    expect(objects).to be_empty
  end
end
