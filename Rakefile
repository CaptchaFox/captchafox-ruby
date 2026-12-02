# frozen_string_literal: true

require "rake/testtask"

# The suite against a local siteverify; needs no network.
Rake::TestTask.new(:test) do |t|
  t.libs << "test"
  t.test_files = FileList["test/**/*_test.rb"]
  t.warning = true
end

# The test against CaptchaFox's siteverify; needs the network.
Rake::TestTask.new(:"test:live") do |t|
  t.libs << "test"
  t.test_files = FileList["test/live_siteverify.rb"]
  t.warning = true
end

# Writes the gem to pkg/.
task :build do
  specification = Gem::Specification.load("captchafox.gemspec")
  mkdir_p "pkg"
  sh "gem", "build", "captchafox.gemspec", "--output", "pkg/#{specification.file_name}"
end

task default: :test
