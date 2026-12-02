# frozen_string_literal: true

# Verifies the public test keys against CaptchaFox's siteverify; needs the network. Its name keeps it out of the
# suite: rake test:live runs it.

require "minitest/autorun"
require "captchafox"

class LiveSiteverifyTest < Minitest::Test
  PASSING_SECRET = "ok_11111111000000001111111100000000"
  FAILING_SECRET = "ok_FFFFFFFF00000000FFFFFFFF00000000"
  SITEKEY = "sk_11111111000000001111111100000000"
  TOKEN = "11111111000000001111111100000000"

  def test_the_test_key_passes
    assert_instance_of CaptchaFox::Verification::Passed, CaptchaFox::Client.new(PASSING_SECRET).verify(TOKEN)
  end

  def test_the_test_key_passes_with_sitekey_and_remote_ip
    verification = CaptchaFox::Client.new(PASSING_SECRET).verify(TOKEN, sitekey: SITEKEY, remote_ip: "203.0.113.7")

    assert_instance_of CaptchaFox::Verification::Passed, verification
  end

  def test_the_failing_test_key_is_rejected
    verification = CaptchaFox::Client.new(FAILING_SECRET).verify(TOKEN)

    assert_instance_of CaptchaFox::Verification::Rejected, verification
    assert_equal ["timeout-or-duplicate"], verification.error_codes
  end
end
