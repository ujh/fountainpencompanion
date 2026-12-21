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

  it "caches a file that may be withdrawn only as long as it is given, at the CDN edge too" do
    upload(client:, max_age: 300)

    expect(client.api_requests.sole[:params]).to include(
      cache_control: "public, max-age=300",
      metadata: {
        "max-age" => "300"
      }
    )
  end

  it "fails when the bucket refuses the file" do
    client.stub_responses(:put_object, "AccessDenied")

    expect { upload(client:) }.to raise_error(Aws::S3::Errors::AccessDenied)
  end

  it "uploads to the bucket it is given and returns the URL under the public URL it is given" do
    url = upload(client:, bucket: "dev-bucket", public_url: "http://spaces.test:8333/dev-bucket/")

    expect(url).to eq("http://spaces.test:8333/dev-bucket/year-in-review/2026/community-abc.png")
    expect(client.api_requests.sole[:params][:bucket]).to eq("dev-bucket")
  end

  describe ".default_client" do
    it "talks to the nyc3 Spaces endpoint with the credentials from the environment" do
      client =
        described_class.default_client(
          "DO_SPACES_KEY" => "key-id",
          "DO_SPACES_SECRET" => "secret-key"
        )

      expect(client.config.region).to eq("nyc3")
      expect(client.config.endpoint.to_s).to eq("https://nyc3.digitaloceanspaces.com")
      expect(client.config.force_path_style).to be(false)
      expect(client.config.credentials.access_key_id).to eq("key-id")
      expect(client.config.credentials.secret_access_key).to eq("secret-key")
      expect(client.config.request_checksum_calculation).to eq("when_required")
      expect(client.config.response_checksum_validation).to eq("when_required")
    end

    it "takes further client options" do
      client =
        described_class.default_client(
          { "DO_SPACES_KEY" => "key-id", "DO_SPACES_SECRET" => "secret-key" },
          { http_open_timeout: 2, retry_limit: 1 }
        )

      expect(client.config.http_open_timeout).to eq(2)
      expect(client.config.retry_limit).to eq(1)
      expect(client.config.region).to eq("nyc3")
    end

    it "talks to another endpoint with path-style URLs when the environment names one" do
      client =
        described_class.default_client(
          "DO_SPACES_KEY" => "key-id",
          "DO_SPACES_SECRET" => "secret-key",
          "DO_SPACES_ENDPOINT" => "http://spaces:8333"
        )

      expect(client.config.endpoint.to_s).to eq("http://spaces:8333")
      expect(client.config.force_path_style).to be(true)
    end

    it "uploads to the bucket under that endpoint" do
      upload_request =
        stub_request(:put, "http://spaces:8333/fpc/a/b.png").with(
          body: "PNG",
          headers: {
            "Content-Type" => "image/png",
            "X-Amz-Acl" => "public-read"
          }
        )
      client =
        described_class.default_client(
          "DO_SPACES_KEY" => "key-id",
          "DO_SPACES_SECRET" => "secret-key",
          "DO_SPACES_ENDPOINT" => "http://spaces:8333"
        )

      described_class.new(key: "a/b.png", body: "PNG", content_type: "image/png", client:).perform

      expect(upload_request).to have_been_requested
    end

    [{}, { "DO_SPACES_KEY" => "key-id" }, { "DO_SPACES_SECRET" => "secret-key" }].each do |env|
      it "refuses to build a client without both credentials (#{env.keys.join(", ").presence || "none"})" do
        expect { described_class.default_client(env) }.to raise_error(
          SpacesUpload::MissingCredentials,
          "Set DO_SPACES_KEY and DO_SPACES_SECRET to upload to Spaces"
        )
      end
    end

    it "reads the credentials from the process environment" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("DO_SPACES_KEY").and_return("key-id")
      allow(ENV).to receive(:[]).with("DO_SPACES_SECRET").and_return("secret-key")

      expect(described_class.default_client.config.credentials.access_key_id).to eq("key-id")
    end
  end

  describe "without credentials" do
    it "refuses to upload, in production as anywhere else" do
      allow(Rails.env).to receive(:production?).and_return(true)

      expect { upload }.to raise_error(SpacesUpload::MissingCredentials)
    end
  end

  describe "the bucket and the public URL" do
    it "are the production ones by default" do
      expect(described_class.default_bucket({})).to eq("fpc")
      expect(described_class.default_public_url({})).to eq(
        "https://fpc.nyc3.cdn.digitaloceanspaces.com"
      )
    end

    it "come from the environment when it sets them" do
      env = {
        "DO_SPACES_BUCKET" => "dev-bucket",
        "DO_SPACES_PUBLIC_URL" => "http://spaces.fountainpencompanion.orb.local:8333/dev-bucket"
      }

      expect(described_class.default_bucket(env)).to eq("dev-bucket")
      expect(described_class.default_public_url(env)).to eq(
        "http://spaces.fountainpencompanion.orb.local:8333/dev-bucket"
      )
    end

    it "ignore empty settings" do
      env = { "DO_SPACES_BUCKET" => "", "DO_SPACES_PUBLIC_URL" => "" }

      expect(described_class.default_bucket(env)).to eq("fpc")
      expect(described_class.default_public_url(env)).to eq(
        "https://fpc.nyc3.cdn.digitaloceanspaces.com"
      )
    end
  end

  it "runs the test suite without the development Spaces settings, as CI has no Spaces service" do
    expect(ENV.keys.grep(/\ADO_SPACES_/)).to be_empty
    expect(described_class.default_bucket).to eq("fpc")
  end
end
