require "rails_helper"

describe SpacesUpload do
  let(:client) do
    Aws::S3::Client.new(stub_responses: true, request_checksum_calculation: "when_required")
  end

  def upload(**options)
    described_class.new(
      key: "year-in-review/2026/community-abc.png",
      body: "PNG",
      content_type: "image/png",
      **options
    ).perform
  end

  it "uploads a public file to the fpc bucket and returns its CDN URL" do
    url = upload(client:)

    expect(url).to eq(
      "https://fpc.nyc3.cdn.digitaloceanspaces.com/year-in-review/2026/community-abc.png"
    )
    request = client.api_requests.sole
    expect(request[:operation_name]).to eq(:put_object)
    expect(request[:params]).to eq(
      bucket: "fpc",
      key: "year-in-review/2026/community-abc.png",
      body: "PNG",
      acl: "public-read",
      content_type: "image/png",
      cache_control: "public, max-age=31536000, immutable"
    )
  end

  it "fails when the bucket refuses the file" do
    client.stub_responses(:put_object, "AccessDenied")

    expect { upload(client:) }.to raise_error(Aws::S3::Errors::AccessDenied)
  end

  describe ".default_client" do
    def with_credentials(key, secret)
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("DO_SPACES_KEY").and_return(key)
      allow(ENV).to receive(:[]).with("DO_SPACES_SECRET").and_return(secret)
    end

    it "talks to the nyc3 Spaces endpoint with the credentials from the environment" do
      with_credentials("key-id", "secret-key")

      client = described_class.default_client

      expect(client.config.region).to eq("nyc3")
      expect(client.config.endpoint.to_s).to eq("https://nyc3.digitaloceanspaces.com")
      expect(client.config.credentials.access_key_id).to eq("key-id")
      expect(client.config.credentials.secret_access_key).to eq("secret-key")
      expect(client.config.request_checksum_calculation).to eq("when_required")
      expect(client.config.response_checksum_validation).to eq("when_required")
    end

    it "has no client without both credentials outside production" do
      with_credentials("key-id", nil)

      expect(described_class.default_client).to be_nil
    end

    it "refuses to run in production without credentials" do
      with_credentials(nil, nil)
      allow(Rails.env).to receive(:production?).and_return(true)

      expect { upload }.to raise_error(
        SpacesUpload::MissingCredentials,
        "Set DO_SPACES_KEY and DO_SPACES_SECRET to upload to Spaces"
      )
    end
  end

  describe "without credentials in development and test" do
    let(:folder) { Pathname.new(Dir.mktmpdir) }

    before { allow(described_class).to receive(:local_root).and_return(folder) }

    after { FileUtils.rm_rf(folder) }

    it "writes the file to the local folder and returns its URL on the app's host" do
      allow(described_class).to receive(:default_client).and_return(nil)

      url = upload

      expect(url).to eq("http://example.com/spaces-dev/year-in-review/2026/community-abc.png")
      path = described_class.local_root.join("year-in-review/2026/community-abc.png")
      expect(File.binread(path)).to eq("PNG")
    end
  end

  it "serves the local folder from public/, which git ignores" do
    expect(described_class.local_root).to eq(Rails.public_path.join("spaces-dev"))
    expect(`git check-ignore public/spaces-dev/x.png`.strip).to eq("public/spaces-dev/x.png")
  end
end
