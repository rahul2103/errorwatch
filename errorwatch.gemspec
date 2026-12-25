# frozen_string_literal: true

require_relative "lib/errorwatch/version"

Gem::Specification.new do |spec|
  spec.name = "errorwatch"
  spec.version = Errorwatch::VERSION
  spec.authors = ["Rahul"]
  spec.email = ["rahul2103@example.com"]

  spec.summary = "Self-hosted Rails error tracking"
  spec.description = "Capture and group Rails errors in a mountable, database-backed dashboard."
  spec.homepage = "https://github.com/rahul2103/errorwatch"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"
  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/rahul2103/errorwatch"
  spec.metadata["changelog_uri"] = "https://github.com/rahul2103/errorwatch/blob/main/CHANGELOG.md"

  # Uncomment the line below to require MFA for gem pushes.
  # This helps protect your gem from supply chain attacks by ensuring
  # no one can publish a new version without multi-factor authentication.
  # See: https://guides.rubygems.org/mfa-requirement-opt-in/
  # spec.metadata["rubygems_mfa_required"] = "true"

  # Specify which files should be added to the gem when it is released.
  # The `git ls-files -z` loads the files in the RubyGem that have been added into git.
  spec.files = Dir.chdir(__dir__) do
    Dir["{app,bin,config,db,lib,sig}/**/*", "LICENSE.txt", "CHANGELOG.md", "README.md"]
      .select { |file| File.file?(file) }
  end
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  spec.add_dependency "rails", ">= 5.0", "< 9.0"
end
