# frozen_string_literal: true

module CaptchaFox
  # The outcomes of a verification that siteverify answered. When it cannot be evaluated, Client#verify raises
  # VerificationUnavailableError instead.
  module Verification
    # siteverify answered "success": true. challenge_ts, an ISO 8601 timestamp, and hostname are nil where it sent
    # none.
    Passed = Data.define(:challenge_ts, :hostname) do
      def initialize(challenge_ts: nil, hostname: nil)
        super(challenge_ts: challenge_ts.dup.freeze, hostname: hostname.dup.freeze)
      end

      def passed?
        true
      end
    end

    # siteverify answered "success": false, or the token was empty. error_codes holds its error codes, such as
    # "timeout-or-duplicate", possibly none.
    Rejected = Data.define(:error_codes) do
      def initialize(error_codes:)
        super(error_codes: error_codes.map { |code| code.dup.freeze }.freeze)
      end

      def passed?
        false
      end
    end
  end
end
