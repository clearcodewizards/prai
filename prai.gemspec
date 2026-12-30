# frozen_string_literal: true

require_relative "lib/prai/version"

Gem::Specification.new do |spec|
  spec.name = "prai"
  spec.version = Prai::VERSION
  spec.authors = ["PRai contributors"]
  spec.license = "MIT"
  spec.homepage = "https://github.com/clearcodewizards/prai"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["bug_tracker_uri"] = "#{spec.homepage}/issues"
  spec.summary = "Review Git diffs in GitHub Actions, GitLab CI, or locally with RubyLLM"
  spec.required_ruby_version = ">= 3.2"

  spec.files = Dir["lib/**/*.rb", "bin/prai", "examples/*.yml", "README.md", "LICENSE"]
  spec.bindir = "bin"
  spec.executables = ["prai"]

  spec.add_dependency "faraday", "~> 2.0"
  spec.add_dependency "ruby_llm", "~> 2.2"
end
