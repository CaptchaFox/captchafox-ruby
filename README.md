# CaptchaFox for Ruby

Official [CaptchaFox](https://captchafox.com) integration for Ruby. It verifies the answers of the widget with
CaptchaFox.

## Compatibility

| Ruby | Library |
|---|---|
| 3.3, 3.4, 4.0 | 1.x |

Ruby 3.2 and older are not supported: RubyGems and Bundler do not install the library there.

## Installation

```bash
bundle add captchafox
```

or in your `Gemfile`:

```ruby
gem "captchafox", "~> 1.0"
```

Without Bundler, run `gem install captchafox`. The library needs nothing but the libraries Ruby ships.

## Configuration

### Get your keys

In the [CaptchaFox portal](https://portal.captchafox.com), open your website under **Sites > Site Details** and copy
the **site key** and the **secret key**.

### Set up the library

Create a `CaptchaFox::Client` once with the secret key of your site and reuse it; it is thread-safe. Keep the secret
key in your configuration or environment, not in source code:

```ruby
require "captchafox"

CAPTCHAFOX = CaptchaFox::Client.new(ENV.fetch("CAPTCHAFOX_SECRET"))
```

### Options

| Option | Default | Meaning |
|---|---|---|
| `timeout` | 5 seconds | How long a verification may take, from connecting to CaptchaFox to the end of its answer: `CaptchaFox::Client.new(secret, timeout: 3)`. |

## Usage

The widget adds the token to the form as the POST parameter `cf-captcha-response`. Verify it on the server before
the form is processed, here in a Rails controller:

```ruby
begin
  verification = CAPTCHAFOX.verify(params["cf-captcha-response"], sitekey: SITE_KEY, remote_ip: request.remote_ip)
  unless verification.passed?
    # Reject the form.
  end
rescue CaptchaFox::VerificationUnavailableError
  # CaptchaFox gave no usable answer: decide whether the form passes.
end
```

`verify(token)` sends the token alone; `verify(token, sitekey:, remote_ip:)` also sends the site key the token was
issued for and the visitor's IP address, each only when it is not `nil` or empty. Each of them is a `String` or
`nil`; anything else, such as a form field sent as an array, raises `TypeError`.

A verification has one of three outcomes:

- `CaptchaFox::Verification::Passed`: CaptchaFox accepted the token. `challenge_ts` and `hostname` hold the time of
  the challenge and the hostname of the site, where CaptchaFox sent them.
- `CaptchaFox::Verification::Rejected`: CaptchaFox rejected the token; `error_codes` holds its error codes, such as
  `timeout-or-duplicate`, possibly none. An empty or missing token is rejected with `missing-input-response` without
  asking CaptchaFox.
- `CaptchaFox::VerificationUnavailableError`: CaptchaFox gave no usable answer; see
  [If CaptchaFox is unreachable](#if-captchafox-is-unreachable).

`Passed` and `Rejected` are objects, and every object is true in a condition: check `passed?` or the class, never the
result of `verify` alone. Both work with pattern matching:

```ruby
case CAPTCHAFOX.verify(token)
in CaptchaFox::Verification::Passed(hostname:)
  # ...
in CaptchaFox::Verification::Rejected(error_codes:)
  # ...
end
```

## Operation

### If CaptchaFox is unreachable

When CaptchaFox cannot be reached, does not complete its answer within the timeout, answers with an HTTP status other
than 200, or with a body that is no valid answer, `verify` raises `CaptchaFox::VerificationUnavailableError`. Your
code decides whether the form passes then: letting it through keeps your forms available during an outage, rejecting
it keeps them protected. Tokens that CaptchaFox rejects are always `Rejected`.

`http_status` of the error is the HTTP status when it was not 200, otherwise `nil`. A 429 is a rate limit, no outage:
reject the form then, since a visitor who sends many requests can cause it.

### Log

The library logs and prints nothing. The messages of its errors never contain the secret key. An error names the
class of the failure underneath in its message and keeps no cause.

### Visitor IP

The visitor's IP address is sent only when you pass it as `remote_ip`. Behind a reverse proxy or load balancer, pass
the visitor's address that the proxy forwards, not the address of the proxy.

### Proxy

The library connects to CaptchaFox directly. It does not use a proxy that the environment names, such as
`http_proxy`.

### Privacy

CaptchaFox is operated by Scoria Labs GmbH, Germany. How CaptchaFox processes data and how to get a data processing
agreement is described in the [CaptchaFox Privacy Center](https://captchafox.com/privacy). A suggested paragraph for
your privacy policy is on the [GDPR page](https://captchafox.com/privacy/gdpr).

## License

Apache-2.0. See [LICENSE](LICENSE).
