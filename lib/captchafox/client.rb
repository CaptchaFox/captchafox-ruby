# frozen_string_literal: true

require "json"
require "net/http"
require "timeout"
require "uri"

module CaptchaFox
  # Verifies tokens of the CaptchaFox widget with the secret key of a site. Create it once and reuse it; it is
  # thread-safe.
  class Client
    ENDPOINT = URI("https://api.captchafox.com/siteverify").freeze
    private_constant :ENDPOINT

    # Every string of a body, with the colon that makes it a member name, or a slash outside strings.
    TOKENS = /"(?:[^"\\]|\\.)*"(\s*:)?|\//m
    private_constant :TOKENS

    # timeout is how long a verification may take in seconds, from connecting to siteverify to the end of its answer.
    def initialize(secret_key, timeout: 5)
      # Error trackers record the local variables of the frames an exception passes, so the secret key leaves the
      # locals of this frame before an argument error can be raised here.
      @secret_key = secret_key
      secret_key = nil

      unless @secret_key.is_a?(String)
        raise TypeError, "the secret key is no String"
      end

      if @secret_key.empty?
        raise ArgumentError, "the secret key is empty"
      end

      unless timeout.is_a?(Numeric) && timeout.real? && timeout.finite? && timeout.positive?
        raise ArgumentError, "the timeout is not a positive number of seconds"
      end

      @timeout = timeout
      @endpoint = ENDPOINT
    end

    # Verifies a token, issued for sitekey to a visitor at remote_ip; each of them is sent only when it is not nil or
    # empty. A nil or empty token is rejected with "missing-input-response" without a request. Returns a
    # Verification::Passed or Verification::Rejected; raises VerificationUnavailableError if siteverify cannot be
    # evaluated.
    def verify(token, sitekey: nil, remote_ip: nil)
      { token: token, sitekey: sitekey, remote_ip: remote_ip }.each do |name, value|
        unless value.nil? || value.is_a?(String)
          raise TypeError, "#{name} is no String"
        end
      end

      if token.nil? || token.empty?
        return Verification::Rejected.new(error_codes: ["missing-input-response"])
      end

      evaluate(exchange(request(token, sitekey, remote_ip)))
    end

    def inspect
      "#<#{self.class.name} timeout=#{@timeout}>"
    end

    private

    # Error trackers record the local variables of the frames an exception passes, so the form with the secret key is
    # built in this frame, which ends before the network is used. The inspect form of the request leaves its body out.
    def request(token, sitekey, remote_ip)
      fields = { "secret" => @secret_key, "response" => token }
      if sitekey && !sitekey.empty?
        fields["sitekey"] = sitekey
      end
      if remote_ip && !remote_ip.empty?
        fields["remoteIp"] = remote_ip
      end

      request = Net::HTTP::Post.new(@endpoint, "User-Agent" => "captchafox-ruby/#{VERSION}")
      request.set_form_data(fields)
      request
    end

    def exchange(request)
      status = nil
      options = {
        use_ssl: @endpoint.scheme == "https",
        # Net::HTTP of Ruby 3.3 and 3.4 bounds the connect with a Timeout of its own, which can fire after the
        # deadline below ended the verification, in the caller's next call; the deadline alone bounds the connect.
        open_timeout: nil,
        read_timeout: @timeout,
        write_timeout: @timeout,
        # By default Net::HTTP takes a body that ends before its Content-Length as complete.
        ignore_eof: false
      }
      # The timeouts of Net::HTTP bound each operation alone, so an answer that trickles in would never end; one
      # deadline bounds the whole exchange.
      Timeout.timeout(@timeout) do
        # nil: no proxy from the environment.
        Net::HTTP.start(@endpoint.hostname, @endpoint.port, nil, options) do |http|
          http.request(request) { |response| status = response.code }
        end
      end
    rescue Timeout::Error
      expect_ok(status)
      raise_unavailable("siteverify did not answer within #{@timeout} seconds")
    rescue StandardError => e
      expect_ok(status)
      raise_unavailable("siteverify could not be reached or gave no valid HTTP answer (#{e.class})")
    end

    def evaluate(response)
      expect_ok(response.code)

      body = response.body.to_s.dup.force_encoding(Encoding::UTF_8)
      unless body.valid_encoding?
        raise_unavailable("siteverify answered with a body that is no UTF-8")
      end

      begin
        # strict? refuses repeated member names and comments for every version of json. Unpatched json 2.13 to 2.18.2
        # refuse repeated names through a format string flaw (CVE-2026-33210); later versions warn about both.
        answer = JSON.parse(body, allow_duplicate_key: true, allow_comments: false)
      rescue JSON::ParserError
        raise_unavailable("siteverify answered with a body that is no JSON")
      end

      unless answer.is_a?(Hash)
        raise_unavailable("siteverify answered with JSON that is no object")
      end

      unless strict?(body, answer)
        raise_unavailable("siteverify answered with a comment or a repeated member name")
      end

      case answer["success"]
      when true
        Verification::Passed.new(
          challenge_ts: string_or_nil(answer["challenge_ts"]),
          hostname: string_or_nil(answer["hostname"])
        )
      when false
        Verification::Rejected.new(error_codes: strings(answer["error-codes"]))
      else
        raise_unavailable("siteverify answered without a boolean success")
      end
    end

    # Also asked when the body fails to arrive, so that the error gives the status whatever becomes of the body. The
    # status is nil when none arrived.
    def expect_ok(status)
      unless status.nil? || status == "200"
        raise_unavailable("siteverify answered with HTTP status #{status}", http_status: status.to_i)
      end
    end

    # The error keeps no cause: causes are raised in frames of Net::HTTP, Timeout and json, whose local variables,
    # which error trackers record, can hold the request with the secret key.
    def raise_unavailable(message, http_status: nil)
      raise VerificationUnavailableError.new(message, http_status: http_status), cause: nil
    end

    # json accepts comments, and json 2.11 and 2.12 keep the last of repeated member names, such as "success" twice,
    # without an option to refuse either. Of a body that json parsed, a slash outside strings starts a comment, and
    # json keeps fewer members than the body names when a name repeats.
    def strict?(body, answer)
      names = 0
      body.scan(TOKENS) do
        match = Regexp.last_match
        if match[0] == "/"
          return false
        end

        if match[1]
          names += 1
        end
      end

      names == members(answer)
    end

    def members(value)
      case value
      when Hash
        value.size + value.each_value.sum { |member| members(member) }
      when Array
        value.sum { |element| members(element) }
      else
        0
      end
    end

    def string_or_nil(value)
      value.is_a?(String) ? value : nil
    end

    # A rejection stays a rejection when its error codes are malformed; only the entries that are strings are kept.
    def strings(value)
      value.is_a?(Array) ? value.grep(String) : []
    end
  end
end
