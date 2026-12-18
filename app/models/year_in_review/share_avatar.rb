class YearInReview::ShareAvatar
  SIZE = 160
  MAX_BYTES = 200_000
  OPEN_TIMEOUT = 2
  READ_TIMEOUT = 3
  TYPES = { "\x89PNG\r\n\x1A\n".b => "image/png", "\xFF\xD8\xFF".b => "image/jpeg" }.freeze

  class TooLarge < StandardError
  end

  attr_accessor :user

  def initialize(user)
    self.user = user
  end

  def data_uri
    body = fetch
    type = body && TYPES.find { |magic, _| body.start_with?(magic) }&.last
    "data:#{type};base64,#{Base64.strict_encode64(body)}" if type
  end

  private

  def fetch
    uri = URI(user.profile_image_url(size: SIZE))
    Net::HTTP.start(
      uri.host,
      uri.port,
      use_ssl: uri.scheme == "https",
      open_timeout: OPEN_TIMEOUT,
      read_timeout: READ_TIMEOUT,
      write_timeout: READ_TIMEOUT
    ) { |http| read(http, uri) }
  rescue TooLarge,
         Timeout::Error,
         SocketError,
         SystemCallError,
         IOError,
         OpenSSL::SSL::SSLError,
         Net::HTTPBadResponse,
         Net::ProtocolError,
         Zlib::Error
    nil
  end

  def read(http, uri)
    http.request_get(uri.request_uri) do |response|
      return unless response.is_a?(Net::HTTPSuccess)

      body = +"".b
      response.read_body do |chunk|
        body << chunk
        raise TooLarge if body.bytesize > MAX_BYTES
      end
      return body
    end
  end
end
