require "rails_helper"

describe YearInReview::ShareAvatar do
  let(:user) { build(:user, email: "Ink.Fan@Example.com") }
  let(:url) do
    "https://www.gravatar.com/avatar/#{Digest::MD5.hexdigest("ink.fan@example.com")}.jpg?s=160&d=identicon"
  end

  def data_uri
    described_class.new(user).data_uri
  end

  it "fetches the member's Gravatar with identicons as the default and returns it as a data URI" do
    png = SpacesHelpers::PNG_SIGNATURE + "png bytes"
    request = stub_request(:get, url).to_return(body: png)

    expect(data_uri).to eq("data:image/png;base64,#{Base64.strict_encode64(png)}")
    expect(request).to have_been_requested.once
  end

  it "names the type by the bytes, not by the address" do
    jpeg = "\xFF\xD8\xFF\xE0jpeg bytes".b
    stub_request(:get, url).to_return(body: jpeg, headers: { "Content-Type" => "image/png" })

    expect(data_uri).to eq("data:image/jpeg;base64,#{Base64.strict_encode64(jpeg)}")
  end

  it "is nil for anything but a PNG or a JPEG" do
    stub_request(:get, url).to_return(
      body: "<svg onload=alert(1)>",
      headers: {
        "Content-Type" => "image/png"
      }
    )

    expect(data_uri).to be_nil
  end

  it "is nil when Gravatar does not answer with an image" do
    stub_request(:get, url).to_return(status: 404, body: SpacesHelpers::PNG_SIGNATURE)

    expect(data_uri).to be_nil
  end

  it "is nil for an image above the size cap, without reading it all" do
    stub_request(:get, url).to_return(
      body: SpacesHelpers::PNG_SIGNATURE + ("x" * described_class::MAX_BYTES)
    )

    expect(data_uri).to be_nil
  end

  [
    ["a timeout", Net::OpenTimeout],
    ["a slow answer", Net::ReadTimeout],
    ["a refused connection", Errno::ECONNREFUSED],
    ["an unknown host", SocketError],
    ["a TLS failure", OpenSSL::SSL::SSLError]
  ].each do |what, error|
    it "is nil after #{what}" do
      stub_request(:get, url).to_raise(error)

      expect(data_uri).to be_nil
    end
  end

  it "waits only briefly" do
    allow(Net::HTTP).to receive(:start).and_return(nil)

    expect(data_uri).to be_nil

    expect(Net::HTTP).to have_received(:start).with(
      "www.gravatar.com",
      443,
      use_ssl: true,
      open_timeout: 2,
      read_timeout: 3,
      write_timeout: 3
    )
  end
end
