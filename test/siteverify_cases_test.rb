# frozen_string_literal: true

require "json"
require "test_helper"

# Runs every case of the siteverify specification against a local siteverify.
class SiteverifyCasesTest < Minitest::Test
  include Support

  SPECIFICATION = JSON.parse(File.read(File.join(__dir__, "__fixtures__", "siteverify-cases.json")))
  TIMEOUT = 5
  # Short, so that the cases of a siteverify that stops answering end quickly.
  SILENCE_TIMEOUT = 1
  CASE_BOUND = 10

  SPECIFICATION["cases"].each_with_index do |specified, index|
    define_method("test_case_#{index}_#{specified["name"].gsub(/\W+/, "_")}") do
      run_case(specified)
    end
  end

  def test_the_endpoint_is_the_one_of_the_specification
    endpoint = CaptchaFox::Client.new(SECRET).instance_variable_get(:@endpoint)

    assert_equal SPECIFICATION["endpoint"], endpoint.to_s
  end

  private

  def run_case(specified)
    given = specified["input"]
    answer = specified["answer"]
    server = nil
    timeout = TIMEOUT

    if answer.nil?
      server = LocalSiteverify.answering(500, "")
      endpoint = server.endpoint
    elsif !answer.key?("error")
      server = LocalSiteverify.answering(answer["status"], answer["body"])
      endpoint = server.endpoint
    else
      case answer["error"]
      when "timeout"
        server = LocalSiteverify.silent
        endpoint = server.endpoint
        timeout = SILENCE_TIMEOUT
      when "stall"
        server = LocalSiteverify.stalling(answer["status"], answer["body"])
        endpoint = server.endpoint
        timeout = SILENCE_TIMEOUT
      when "connection"
        endpoint = LocalSiteverify.refusing_endpoint
      else
        raise ArgumentError, "unknown answer error #{answer["error"]}"
      end
    end

    begin
      client = CaptchaFox::Client.new(given["secret"], timeout: timeout)
      client.instance_variable_set(:@endpoint, URI(endpoint))
      call = -> { client.verify(given["response"], sitekey: given["sitekey"], remote_ip: given["remoteIp"]) }

      expect_outcome(specified["expect"], given["secret"], call)
      expect_request(specified["request"], server)
    ensure
      server&.close
    end
  end

  def expect_outcome(expect, secret, call)
    case expect["outcome"]
    when "passed"
      verification = bounded(CASE_BOUND, &call)
      assert_instance_of CaptchaFox::Verification::Passed, verification
      assert verification.passed?
      assert_value expect["challengeTs"], verification.challenge_ts
      assert_value expect["hostname"], verification.hostname
    when "rejected"
      verification = bounded(CASE_BOUND, &call)
      assert_instance_of CaptchaFox::Verification::Rejected, verification
      refute verification.passed?
      assert_equal expect["errorCodes"], verification.error_codes
    when "unavailable"
      unavailable = bounded(CASE_BOUND) { raised(&call) }
      assert_instance_of CaptchaFox::VerificationUnavailableError, unavailable.error
      assert_nil unavailable.error.cause
      refute_includes unavailable.exposed, secret
    else
      flunk("unknown outcome #{expect["outcome"]}")
    end
  end

  # assert_equal refuses nil as the expected value.
  def assert_value(expected, actual)
    if expected.nil?
      assert_nil actual
    else
      assert_equal expected, actual
    end
  end

  def expect_request(request, server)
    if request.nil?
      if server
        assert_empty server.requests, "no request arrives"
      end
      return
    end

    assert_equal 1, server.requests.size, "one request arrives"
    received = server.requests.first
    assert_equal "POST", received.method
    assert_equal "/siteverify", received.path
    assert_equal "application/x-www-form-urlencoded", received.content_type
    assert_equal request, received.form
  end
end
