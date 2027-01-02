# frozen_string_literal: true

require "pp"
require "test_helper"

# What the specification's cases leave out.
class ClientTest < Minitest::Test
  include Support

  ROOT = File.expand_path("..", __dir__)

  def test_fields_arrive_unchanged_whatever_their_characters
    server = LocalSiteverify.answering(200, '{"success":true}')
    secret = "ok_a+b&c=d %ä"
    token = "t+&=/?#% ä€"
    client = CaptchaFox::Client.new(secret, timeout: 2)
    client.instance_variable_set(:@endpoint, URI(server.endpoint))

    client.verify(token, sitekey: "sk_1", remote_ip: "2001:db8::1")

    expected = { "secret" => secret, "response" => token, "sitekey" => "sk_1", "remoteIp" => "2001:db8::1" }
    assert_equal expected, server.requests.first.form
    assert_equal "/siteverify", server.requests.first.path
  ensure
    server.close
  end

  def test_a_nil_token_is_rejected_without_a_request
    server = LocalSiteverify.answering(200, '{"success":true}')

    verification = client_of(server).verify(nil)

    assert_equal CaptchaFox::Verification::Rejected.new(error_codes: ["missing-input-response"]), verification
    assert_empty server.requests
  ensure
    server.close
  end

  # A form field sent twice, such as cf-captcha-response[], arrives as an Array.
  def test_arguments_that_are_no_strings_are_refused_without_a_request
    server = LocalSiteverify.answering(200, '{"success":true}')
    client = client_of(server)

    assert_raises(TypeError) { client.verify(%w[a b]) }
    assert_raises(TypeError) { client.verify("token", sitekey: 1) }
    assert_raises(TypeError) { client.verify("token", remote_ip: { "ip" => "203.0.113.7" }) }
    assert_empty server.requests
  ensure
    server.close
  end

  def test_outcomes_are_immutable
    passed = CaptchaFox::Verification::Passed.new(challenge_ts: +"2026-10-20T10:00:00Z", hostname: +"example.com")
    rejected = CaptchaFox::Verification::Rejected.new(error_codes: [+"timeout-or-duplicate"])

    assert_predicate passed, :frozen?
    assert_predicate passed.challenge_ts, :frozen?
    assert_predicate passed.hostname, :frozen?
    assert_predicate rejected, :frozen?
    assert_predicate rejected.error_codes, :frozen?
    assert_predicate rejected.error_codes.first, :frozen?
  end

  def test_the_default_timeout_is_five_seconds
    assert_equal 5, CaptchaFox::Client.new(SECRET).instance_variable_get(:@timeout)
  end

  def test_the_timeout_ends_a_body_that_never_completes_and_closes_the_connection
    server = LocalSiteverify.trickling(200, '{"success":true')

    assert_ends_within_timeout(client_of(server, timeout: 1))
    # The server notices the closed connection when it writes its next space.
    limit = monotonic + 5
    sleep(0.05) while server.broken_at.nil? && monotonic < limit
    refute_nil server.broken_at, "the connection is still open"
  ensure
    server.close
  end

  def test_the_timeout_ends_headers_that_never_complete
    server = LocalSiteverify.trickling_headers(200)

    assert_ends_within_timeout(client_of(server, timeout: 1))
  ensure
    server.close
  end

  # Net::HTTP of Ruby 3.3 raised a timeout of its own in the caller's next call after a connect that did not complete.
  def test_the_timeout_ends_a_connect_that_never_completes_and_nothing_follows
    backlog = FullBacklog.new
    client = CaptchaFox::Client.new(SECRET, timeout: 1)
    client.instance_variable_set(:@endpoint, URI(backlog.endpoint))

    assert_ends_within_timeout(client, idle_after: 2)
  ensure
    backlog.close
  end

  def test_the_timeout_ends_a_tls_handshake_that_never_completes_and_nothing_follows
    server = LocalSiteverify.mute
    client = CaptchaFox::Client.new(SECRET, timeout: 1)
    client.instance_variable_set(:@endpoint, URI(server.endpoint.sub("http:", "https:")))

    assert_ends_within_timeout(client, idle_after: 2)
  ensure
    server.close
  end

  def test_a_certificate_that_no_authority_signed_cannot_be_evaluated
    server = LocalSiteverify.over_tls(LocalSiteverify.tls_context("IP:127.0.0.1"), 200, '{"success":true}')

    error = assert_raises(CaptchaFox::VerificationUnavailableError) { client_of(server).verify("token") }
    assert_includes error.message, "OpenSSL::SSL::SSLError"
    assert_empty server.requests
  ensure
    server.close
  end

  def test_a_trusted_certificate_passes_only_for_the_host_of_siteverify
    matching = LocalSiteverify.tls_context("IP:127.0.0.1")
    other = LocalSiteverify.tls_context("DNS:siteverify.example")
    # Trusted by this test process alone; each certificate is new and holds for its own name only.
    OpenSSL::SSL::SSLContext::DEFAULT_CERT_STORE.add_cert(matching.cert)
    OpenSSL::SSL::SSLContext::DEFAULT_CERT_STORE.add_cert(other.cert)
    trusted = LocalSiteverify.over_tls(matching, 200, '{"success":true}')
    misnamed = LocalSiteverify.over_tls(other, 200, '{"success":true}')

    assert_instance_of CaptchaFox::Verification::Passed, client_of(trusted).verify("token")
    error = assert_raises(CaptchaFox::VerificationUnavailableError) { client_of(misnamed).verify("token") }
    assert_includes error.message, "OpenSSL::SSL::SSLError"
    assert_empty misnamed.requests
  ensure
    trusted&.close
    misnamed&.close
  end

  def test_no_proxy_from_the_environment_is_used
    proxy = LocalSiteverify.answering(200, '{"success":true}')
    names = %w[http_proxy no_proxy]
    saved = names.to_h { |name| [name, ENV.fetch(name, nil)] }
    ENV["http_proxy"] = proxy.endpoint.delete_suffix("/siteverify")
    ENV.delete("no_proxy")
    client = CaptchaFox::Client.new(SECRET, timeout: 2)
    # Net::HTTP never takes a proxy for an address of the loopback interface; .invalid never resolves.
    client.instance_variable_set(:@endpoint, URI("http://siteverify.invalid/siteverify"))

    assert_raises(CaptchaFox::VerificationUnavailableError) { bounded(10) { client.verify("token") } }
    assert_empty proxy.requests
  ensure
    saved.each { |name, value| ENV[name] = value }
    proxy.close
  end

  def test_the_secret_key_is_not_in_the_representation
    client = CaptchaFox::Client.new(SECRET)

    refute_includes client.inspect, SECRET
    refute_includes client.to_s, SECRET
    refute_includes client.pretty_inspect, SECRET
  end

  def test_nothing_is_printed
    server = LocalSiteverify.answering(500, "")

    assert_output("", "") do
      assert_raises(CaptchaFox::VerificationUnavailableError) { client_of(server).verify("token") }
    end
  ensure
    server.close
  end

  def test_an_empty_secret_key_or_no_positive_timeout_is_refused_without_the_secret_key
    assert_raises(ArgumentError) { CaptchaFox::Client.new("") }

    refused = raised { CaptchaFox::Client.new(SECRET.to_sym) }
    assert_instance_of TypeError, refused.error
    refute_includes refused.exposed, SECRET

    [0, -1, Float::NAN, Float::INFINITY, Complex(1, 1), "5", nil].each do |timeout|
      refused = raised { CaptchaFox::Client.new(SECRET, timeout: timeout) }
      assert_instance_of ArgumentError, refused.error, timeout.inspect
      refute_includes refused.exposed, SECRET
    end
  end

  def test_the_library_needs_only_what_ruby_ships
    specification = Gem::Specification.load(File.join(ROOT, "captchafox.gemspec"))
    assert_empty specification.runtime_dependencies
    assert_equal Gem::Requirement.new(">= 3.3"), specification.required_ruby_version

    Dir[File.join(ROOT, "lib", "**", "*.rb")].each do |source|
      File.read(source).scan(/^\s*require\s+"([^"]+)"/).flatten.each do |feature|
        assert shipped?(feature), "#{File.basename(source)} requires #{feature}, which Ruby does not ship"
      end
    end
  end

  # Answers of siteverify that the specification's cases leave out.

  def test_a_success_with_a_status_other_than_200_cannot_be_evaluated
    [201, 204, 302].each do |status|
      assert_unavailable(LocalSiteverify.answering(status, '{"success":true}'))
    end
  end

  def test_bodies_that_are_no_valid_answer_cannot_be_evaluated
    [
      '{"success":false,"success":true}',
      '{"success":false,"\\u0073uccess":true}',
      '{"success":true,"x":[{"a":1,"a":2}]}',
      '{"success":true /* a comment */}',
      "{\"success\":true}\n// a comment",
      '{"success":true,"x":NaN}',
      '{"success":true,"x":-Infinity}',
      "{\"success\":true,\"hostname\":\"\xE4\"}".b,
      "{\"success\":true,\"x\":#{"[" * 1000}#{"]" * 1000}}",
      ""
    ].each do |body|
      assert_unavailable(LocalSiteverify.answering(200, body))
    end
  end

  def test_answers_that_are_no_valid_http_cannot_be_evaluated
    [
      "garbage\r\n\r\n",
      "HTTP/1.1 200 OK\r\nContent-Length: 40\r\n\r\n{\"success\":true}",
      "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n10\r\n{\"success\":true}\r\n",
      "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\n{\"success\":true}\r\n0\r\n\r\n"
    ].each do |answer|
      assert_unavailable(LocalSiteverify.raw(answer))
    end
  end

  def test_strings_with_slashes_colons_and_quotes_pass
    body = '{"success":true,"hostname":"a/b:\\"c\\"","x":{"y":"//","z":"/*"},"e":["k:"]}'
    server = LocalSiteverify.answering(200, body)

    assert_equal 'a/b:"c"', client_of(server).verify("token").hostname
  ensure
    server.close
  end

  def test_a_chunked_success_passes
    answer = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\na\r\n{\"success\"\r\n6\r\n:true}\r\n0\r\n\r\n"
    server = LocalSiteverify.raw(answer)

    assert_instance_of CaptchaFox::Verification::Passed, client_of(server).verify("token")
  ensure
    server.close
  end

  def test_the_error_gives_the_http_status_of_an_answer_other_than_200
    [302, 429, 503].each do |status|
      server = LocalSiteverify.answering(status, '{"success":true}')
      assert_equal status, raised { client_of(server).verify("token") }.error.http_status
    ensure
      server.close
    end
  end

  def test_the_error_gives_the_http_status_whatever_becomes_of_the_body
    {
      "a body cut off" => "Content-Length: 40\r\n\r\n{}",
      "a chunk cut off" => "Transfer-Encoding: chunked\r\n\r\nff\r\n{}",
      "a body that is no gzip" => "Content-Encoding: gzip\r\nContent-Length: 2\r\n\r\n{}"
    }.each do |name, rest|
      server = LocalSiteverify.raw("HTTP/1.1 429 Too Many Requests\r\n#{rest}")
      unavailable = raised { client_of(server).verify("token") }
      assert_equal 429, unavailable.error.http_status, name
      assert_nil unavailable.error.cause
      refute_includes unavailable.exposed, SECRET
    ensure
      server.close
    end

    server = LocalSiteverify.stalling(429, "{")
    assert_equal 429, raised { client_of(server, timeout: 1).verify("token") }.error.http_status
  ensure
    server.close
  end

  def test_the_error_gives_no_http_status_without_such_an_answer
    server = LocalSiteverify.answering(200, "{}")
    assert_nil raised { client_of(server).verify("token") }.error.http_status

    client = client_of(server)
    client.instance_variable_set(:@endpoint, URI(LocalSiteverify.refusing_endpoint))
    assert_nil raised { client.verify("token") }.error.http_status
  ensure
    server.close
  end

  private

  def monotonic
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  # idle_after: seconds the calling thread waits after the verification, where a timeout that fires late would land.
  def assert_ends_within_timeout(client, idle_after: 0)
    start = monotonic
    bounded(10) do
      assert_raises(CaptchaFox::VerificationUnavailableError) { client.verify("token") }
      elapsed = monotonic - start
      assert_operator elapsed, :<, 3, format("the verification took %.1f s", elapsed)
      sleep(idle_after)
    end
  end

  def assert_unavailable(server)
    unavailable = bounded(10) { raised { client_of(server).verify("token") } }
    assert_instance_of CaptchaFox::VerificationUnavailableError, unavailable.error
    assert_nil unavailable.error.cause
    refute_includes unavailable.exposed, SECRET
  ensure
    server.close
  end

  # A feature of Ruby itself or of a gem that Ruby ships as a default gem.
  def shipped?(feature)
    path = $LOAD_PATH.resolve_feature_path(feature)&.last
    if path.nil?
      return false
    end

    specification = Gem::Specification.find_by_path(feature)
    if specification.nil?
      return path.start_with?(RbConfig::CONFIG["rubylibprefix"])
    end

    Gem::Specification.find_all_by_name(specification.name).any?(&:default_gem?)
  end
end
