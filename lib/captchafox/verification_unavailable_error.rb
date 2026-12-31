# frozen_string_literal: true

module CaptchaFox
  # siteverify could not be evaluated: it was not reached, did not answer in time, answered with an HTTP status other
  # than 200, or with a body that is no JSON object with a boolean "success". Whether the protected request passes
  # then is the caller's decision. The error never contains the secret key and keeps no cause.
  class VerificationUnavailableError < StandardError
    # The HTTP status siteverify answered with when it was not 200, such as 429 for a rate limit, otherwise nil.
    attr_reader :http_status

    def initialize(message = nil, http_status: nil)
      super(message)
      @http_status = http_status
    end
  end
end
