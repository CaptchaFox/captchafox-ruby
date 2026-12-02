## 1.0.0

- Verify CaptchaFox tokens with siteverify: `CaptchaFox::Client#verify` returns `CaptchaFox::Verification::Passed` or
  `Rejected`, and raises `CaptchaFox::VerificationUnavailableError` when CaptchaFox cannot be reached in time or
  answers unexpectedly.
- Ruby 3.3 and later, no runtime dependencies.
