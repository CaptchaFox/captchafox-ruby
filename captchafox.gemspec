# frozen_string_literal: true

require_relative "lib/captchafox/version"

Gem::Specification.new do |spec|
  spec.name = "captchafox"
  spec.version = CaptchaFox::VERSION
  spec.summary = "Verifies CaptchaFox tokens with siteverify."
  spec.description = "Official CaptchaFox integration for Ruby. It verifies the answers of the widget with CaptchaFox."
  spec.authors = ["Scoria Labs GmbH"]
  spec.homepage = "https://captchafox.com"
  spec.license = "Apache-2.0"
  spec.required_ruby_version = ">= 3.3"
  spec.metadata = {
    "homepage_uri" => "https://captchafox.com",
    "source_code_uri" => "https://github.com/CaptchaFox/captchafox-ruby",
    "changelog_uri" => "https://github.com/CaptchaFox/captchafox-ruby/blob/main/CHANGELOG.md"
  }
  spec.files = Dir["lib/**/*.rb"] + ["README.md", "CHANGELOG.md", "LICENSE"]
end
