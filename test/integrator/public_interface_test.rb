# frozen_string_literal: true

# Uses the library as an integrator does, by its public names only: a name that goes or changes fails here.

require "minitest/autorun"
require "captchafox"

class PublicInterfaceTest < Minitest::Test
  SECRET = "ok_11111111000000001111111100000000"
  SITEKEY = "sk_11111111000000001111111100000000"

  def describe(verification)
    case verification
    in CaptchaFox::Verification::Passed(challenge_ts:, hostname:)
      "passed: #{challenge_ts} #{hostname}"
    in CaptchaFox::Verification::Rejected(error_codes:)
      "rejected: #{error_codes.join(",")}"
    end
  end

  def test_the_public_names
    assert_match(/\A\d+\.\d+\.\d+\z/, CaptchaFox::VERSION)
    assert_operator CaptchaFox::VerificationUnavailableError, :<, StandardError
    assert_equal [[:req, :secret_key], [:key, :timeout]], CaptchaFox::Client.instance_method(:initialize).parameters
    assert_equal [[:req, :token], [:key, :sitekey], [:key, :remote_ip]],
                 CaptchaFox::Client.instance_method(:verify).parameters
  end

  # An empty token is rejected without a request, so no network is needed.
  def test_every_public_member_is_reachable
    client = CaptchaFox::Client.new(SECRET)
    with_timeout = CaptchaFox::Client.new(SECRET, timeout: 3)

    assert_equal "rejected: missing-input-response", describe(client.verify(""))
    assert_equal "rejected: missing-input-response", describe(client.verify(nil))
    verification = with_timeout.verify("", sitekey: SITEKEY, remote_ip: "203.0.113.7")
    assert_equal "rejected: missing-input-response", describe(verification)
    refute verification.passed?
  end

  def test_outcomes_can_be_built_for_the_integrators_own_tests
    passed = CaptchaFox::Verification::Passed.new(challenge_ts: "2026-10-20T10:00:00Z", hostname: "example.com")
    rejected = CaptchaFox::Verification::Rejected.new(error_codes: ["timeout-or-duplicate"])

    assert_equal "passed: 2026-10-20T10:00:00Z example.com", describe(passed)
    assert passed.passed?
    assert_equal "passed:  ", describe(CaptchaFox::Verification::Passed.new)
    assert_equal "rejected: timeout-or-duplicate", describe(rejected)
    assert_equal rejected, CaptchaFox::Verification::Rejected.new(error_codes: ["timeout-or-duplicate"])
  end

  def test_the_error_can_be_built_for_the_integrators_own_tests
    unavailable = CaptchaFox::VerificationUnavailableError.new("rate limit", http_status: 429)

    assert_equal "rate limit", unavailable.message
    assert_equal 429, unavailable.http_status
    assert_nil CaptchaFox::VerificationUnavailableError.new("outage").http_status
  end
end
