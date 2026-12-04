require "rails_helper"

describe SafeHttp do
  def stub_resolv(host, addresses)
    allow(Resolv).to receive(:getaddresses).with(host).and_return(addresses)
  end

  describe ".allowed?" do
    it "returns false for blank/invalid URLs" do
      expect(SafeHttp.allowed?(nil)).to be false
      expect(SafeHttp.allowed?("")).to be false
      expect(SafeHttp.allowed?("not a url")).to be false
    end

    it "returns false for non-http(s) schemes" do
      expect(SafeHttp.allowed?("file:///etc/passwd")).to be false
      expect(SafeHttp.allowed?("javascript:alert(1)")).to be false
      expect(SafeHttp.allowed?("data:text/html,<script>")).to be false
      expect(SafeHttp.allowed?("ftp://example.com/x")).to be false
    end

    it "returns false for loopback hosts" do
      expect(SafeHttp.allowed?("http://127.0.0.1/")).to be false
      expect(SafeHttp.allowed?("http://[::1]/")).to be false
    end

    it "returns false for private IPv4 ranges" do
      expect(SafeHttp.allowed?("http://10.0.0.1/")).to be false
      expect(SafeHttp.allowed?("http://192.168.1.1/")).to be false
      expect(SafeHttp.allowed?("http://172.16.0.1/")).to be false
    end

    it "returns false for link-local / metadata addresses" do
      expect(SafeHttp.allowed?("http://169.254.169.254/latest/meta-data/")).to be false
    end

    it "returns false for CGNAT 100.64.0.0/10" do
      expect(SafeHttp.allowed?("http://100.64.0.1/")).to be false
    end

    it "returns false for IPv6 unique-local addresses (fc00::/7)" do
      expect(SafeHttp.allowed?("http://[fd00::1]/")).to be false
    end

    it "returns false for IPv4-mapped IPv6 loopback" do
      expect(SafeHttp.allowed?("http://[::ffff:127.0.0.1]/")).to be false
    end

    it "returns false for 0.0.0.0 sentinel" do
      expect(SafeHttp.allowed?("http://0.0.0.0/")).to be false
    end

    it "returns true when the host resolves to a public IPv4 address" do
      stub_resolv("example.com", ["93.184.216.34"])
      expect(SafeHttp.allowed?("https://example.com/x")).to be true
    end

    it "returns false when the host resolves only to private addresses (DNS-rebinding)" do
      stub_resolv("evil.example", ["10.0.0.1"])
      expect(SafeHttp.allowed?("http://evil.example/")).to be false
    end

    it "returns false when the host returns mixed public + private answers" do
      stub_resolv("mixed.example", %w[93.184.216.34 10.0.0.1])
      expect(SafeHttp.allowed?("http://mixed.example/")).to be false
    end
  end

  describe ".safe_link?" do
    it "returns true for a plain http(s) url to a public host" do
      expect(SafeHttp.safe_link?("https://example.com/review")).to be true
      expect(SafeHttp.safe_link?("http://example.com/review")).to be true
    end

    it "returns false for non-http(s) schemes, including javascript: with a host" do
      expect(SafeHttp.safe_link?("javascript://example.com/%0aalert(1)")).to be false
      expect(SafeHttp.safe_link?("data:text/html,<script>")).to be false
      expect(SafeHttp.safe_link?("ftp://example.com/x")).to be false
    end

    it "returns false for urls with embedded credentials" do
      expect(SafeHttp.safe_link?("https://user:pass@example.com/")).to be false
      expect(SafeHttp.safe_link?("https://user@example.com/")).to be false
    end

    it "returns false for non-routable hosts" do
      expect(SafeHttp.safe_link?("http://127.0.0.1/")).to be false
      expect(SafeHttp.safe_link?("http://192.168.1.1/")).to be false
    end

    it "returns false for blank or unparseable input" do
      expect(SafeHttp.safe_link?(nil)).to be false
      expect(SafeHttp.safe_link?("")).to be false
      expect(SafeHttp.safe_link?("http://exa mple.com/")).to be false
    end
  end

  describe ".parse_link_uri" do
    it "returns the parsed uri for a plain http(s) url" do
      expect(SafeHttp.parse_link_uri("https://example.com/review")).to eq(
        URI("https://example.com/review")
      )
      expect(SafeHttp.parse_link_uri("http://example.com/review")).to eq(
        URI("http://example.com/review")
      )
    end

    it "returns nil for non-http(s) schemes" do
      expect(SafeHttp.parse_link_uri("javascript://example.com/%0aalert(1)")).to be_nil
      expect(SafeHttp.parse_link_uri("data:text/html,<script>")).to be_nil
    end

    it "returns nil for urls with embedded credentials" do
      expect(SafeHttp.parse_link_uri("https://user:pass@example.com/")).to be_nil
      expect(SafeHttp.parse_link_uri("https://user@example.com/")).to be_nil
    end

    it "returns nil for blank or unparseable input" do
      expect(SafeHttp.parse_link_uri(nil)).to be_nil
      expect(SafeHttp.parse_link_uri("http://exa mple.com/")).to be_nil
    end

    it "does not resolve the host" do
      expect(Resolv).not_to receive(:getaddresses)

      expect(SafeHttp.parse_link_uri("http://192.168.1.1/")).to eq(URI("http://192.168.1.1/"))
    end
  end

  describe ".get" do
    it "raises BlockedError on a non-http scheme" do
      expect { SafeHttp.get("file:///etc/passwd") }.to raise_error(SafeHttp::BlockedError)
    end

    it "raises BlockedError when the host resolves to a private address" do
      stub_resolv("rebind.test", ["10.0.0.5"])
      expect { SafeHttp.get("http://rebind.test/") }.to raise_error(SafeHttp::BlockedError)
    end

    it "raises BlockedError before opening the socket for a literal loopback IP" do
      expect { SafeHttp.get("http://127.0.0.1/") }.to raise_error(SafeHttp::BlockedError)
    end

    it "fetches a public URL and returns the response body" do
      stub_resolv("public.test", ["93.184.216.34"])
      stub_request(:get, "http://public.test/").to_return(status: 200, body: "ok")

      response = SafeHttp.get("http://public.test/")
      expect(response.status).to eq(200)
      expect(response.body).to eq("ok")
    end

    it "re-validates the destination on a redirect and blocks rebinding to a private IP" do
      stub_resolv("public.test", ["93.184.216.34"])
      stub_resolv("private.test", ["10.0.0.7"])
      stub_request(:get, "http://public.test/").to_return(
        status: 302,
        headers: {
          "Location" => "http://private.test/"
        }
      )

      expect { SafeHttp.get("http://public.test/") }.to raise_error(SafeHttp::BlockedError)
    end

    it "follows redirects to public destinations" do
      stub_resolv("first.test", ["93.184.216.34"])
      stub_resolv("second.test", ["8.8.8.8"])
      stub_request(:get, "http://first.test/").to_return(
        status: 302,
        headers: {
          "Location" => "http://second.test/x"
        }
      )
      stub_request(:get, "http://second.test/x").to_return(status: 200, body: "redirected")

      response = SafeHttp.get("http://first.test/")
      expect(response.status).to eq(200)
      expect(response.body).to eq("redirected")
    end

    it "caps response body size and raises ResponseTooLarge" do
      stub_resolv("big.test", ["8.8.8.8"])
      big = "x" * (SafeHttp::MAX_BODY_BYTES + 1)
      stub_request(:get, "http://big.test/").to_return(status: 200, body: big)

      expect { SafeHttp.get("http://big.test/") }.to raise_error(SafeHttp::ResponseTooLarge)
    end

    it "rejects an oversized Content-Length before reading the body" do
      stub_resolv("big.test", ["8.8.8.8"])
      stub_request(:get, "http://big.test/").to_return(
        status: 200,
        headers: {
          "Content-Length" => (SafeHttp::MAX_BODY_BYTES + 1).to_s
        },
        body: "tiny"
      )

      expect { SafeHttp.get("http://big.test/") }.to raise_error(SafeHttp::ResponseTooLarge)
    end

    it "asks the server for an uncompressed body so the size cap applies to real bytes" do
      stub_resolv("public.test", ["93.184.216.34"])
      stub_request(:get, "http://public.test/").with(
        headers: {
          "Accept-Encoding" => "identity"
        }
      ).to_return(status: 200, body: "ok")

      expect(SafeHttp.get("http://public.test/").body).to eq("ok")
    end

    it "identifies the app in the User-Agent header" do
      stub_resolv("public.test", ["93.184.216.34"])
      stub_request(:get, "http://public.test/").with(
        headers: {
          "User-Agent" => Fountainpencompanion::USER_AGENT
        }
      ).to_return(status: 200, body: "ok")

      expect(SafeHttp.get("http://public.test/").body).to eq("ok")
    end

    it "keeps the User-Agent header on a cross-origin redirect" do
      stub_resolv("first.test", ["93.184.216.34"])
      stub_resolv("second.test", ["93.184.216.35"])
      stub_request(:get, "http://first.test/").to_return(
        status: 302,
        headers: {
          "Location" => "http://second.test/x"
        }
      )
      stub_request(:get, "http://second.test/x").with(
        headers: {
          "User-Agent" => Fountainpencompanion::USER_AGENT
        }
      ).to_return(status: 200, body: "redirected")

      expect(SafeHttp.get("http://first.test/").body).to eq("redirected")
    end

    it "lets the caller override the User-Agent header" do
      stub_resolv("public.test", ["93.184.216.34"])
      stub_request(:get, "http://public.test/").with(
        headers: {
          "User-Agent" => "Custom/2.0"
        }
      ).to_return(status: 200, body: "ok")

      response = SafeHttp.get("http://public.test/", headers: { "User-Agent" => "Custom/2.0" })

      expect(response.body).to eq("ok")
    end

    it "enforces a total deadline across the whole fetch" do
      stub_const("SafeHttp::TOTAL_TIMEOUT", 0.2)
      stub_resolv("slow.test", ["8.8.8.8"])
      stub_request(:get, "http://slow.test/").to_return do
        sleep 0.5
        { status: 200, body: "late" }
      end

      expect { SafeHttp.get("http://slow.test/") }.to raise_error(Faraday::TimeoutError)
    end

    it "returns the body of the final hop after a redirect" do
      stub_resolv("first.test", ["93.184.216.34"])
      stub_request(:get, "http://first.test/").to_return(
        status: 302,
        body: "interstitial",
        headers: {
          "Location" => "http://first.test/final"
        }
      )
      stub_request(:get, "http://first.test/final").to_return(status: 200, body: "final")

      expect(SafeHttp.get("http://first.test/").body).to eq("final")
    end
  end

  describe "non-2xx status handling" do
    before { stub_resolv("nx.test", ["8.8.8.8"]) }

    it "raises Faraday::ForbiddenError on a 403" do
      stub_request(:get, "http://nx.test/").to_return(status: 403)
      expect { SafeHttp.get("http://nx.test/") }.to raise_error(Faraday::ForbiddenError)
    end

    it "raises Faraday::ResourceNotFound on a 404" do
      stub_request(:get, "http://nx.test/").to_return(status: 404)
      expect { SafeHttp.get("http://nx.test/") }.to raise_error(Faraday::ResourceNotFound)
    end

    it "raises Faraday::ClientError on a 410" do
      stub_request(:get, "http://nx.test/").to_return(status: 410)
      expect { SafeHttp.get("http://nx.test/") }.to raise_error(Faraday::ClientError)
    end

    it "raises Faraday::ServerError on a 500" do
      stub_request(:get, "http://nx.test/").to_return(status: 500)
      expect { SafeHttp.get("http://nx.test/") }.to raise_error(Faraday::ServerError)
    end
  end

  describe "network-level exception wrapping" do
    before { stub_resolv("broken.test", ["8.8.8.8"]) }

    it "wraps SocketError as Faraday::ConnectionFailed" do
      stub_request(:get, "http://broken.test/").to_raise(SocketError.new("getaddrinfo"))
      expect { SafeHttp.get("http://broken.test/") }.to raise_error(Faraday::ConnectionFailed)
    end

    it "wraps Errno::ECONNREFUSED as Faraday::ConnectionFailed" do
      stub_request(:get, "http://broken.test/").to_raise(Errno::ECONNREFUSED)
      expect { SafeHttp.get("http://broken.test/") }.to raise_error(Faraday::ConnectionFailed)
    end

    it "wraps OpenSSL::SSL::SSLError as Faraday::ConnectionFailed" do
      stub_request(:get, "http://broken.test/").to_raise(OpenSSL::SSL::SSLError.new("bad cert"))
      expect { SafeHttp.get("http://broken.test/") }.to raise_error(Faraday::ConnectionFailed)
    end
  end

  describe ".head" do
    it "raises BlockedError before opening the socket for AWS metadata" do
      expect { SafeHttp.head("http://169.254.169.254/latest/meta-data/") }.to raise_error(
        SafeHttp::BlockedError
      )
    end

    it "enforces the total deadline on HEAD as well" do
      stub_const("SafeHttp::TOTAL_TIMEOUT", 0.2)
      stub_resolv("slow.test", ["8.8.8.8"])
      stub_request(:head, "http://slow.test/").to_return do
        sleep 0.5
        { status: 200 }
      end

      expect { SafeHttp.head("http://slow.test/") }.to raise_error(Faraday::TimeoutError)
    end

    it "does not apply the body cap to HEAD responses advertising a large resource" do
      stub_resolv("big.test", ["8.8.8.8"])
      stub_request(:head, "http://big.test/photo.jpg").to_return(
        status: 200,
        headers: {
          "Content-Length" => (SafeHttp::MAX_BODY_BYTES * 3).to_s,
          "Content-Type" => "image/jpeg"
        }
      )

      response = SafeHttp.head("http://big.test/photo.jpg")
      expect(response.status).to eq(200)
      expect(response.body).to eq("")
    end

    it "fetches a public URL with HEAD" do
      stub_resolv("public.test", ["8.8.8.8"])
      stub_request(:head, "http://public.test/img.png").to_return(
        status: 200,
        headers: {
          "Content-Type" => "image/png"
        }
      )

      response = SafeHttp.head("http://public.test/img.png")
      expect(response.status).to eq(200)
      expect(response.headers["content-type"]).to eq("image/png")
    end

    it "identifies the app in the User-Agent header" do
      stub_resolv("public.test", ["8.8.8.8"])
      stub_request(:head, "http://public.test/img.png").with(
        headers: {
          "User-Agent" => Fountainpencompanion::USER_AGENT
        }
      ).to_return(status: 200)

      expect(SafeHttp.head("http://public.test/img.png").status).to eq(200)
    end
  end
end
