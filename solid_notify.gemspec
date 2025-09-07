# frozen_string_literal: true

require_relative "lib/solid_notify/version"

Gem::Specification.new do |spec|
  spec.name = "solid_notify"
  spec.version = SolidNotify::VERSION
  spec.authors = ["Your Name"]
  spec.email = ["your.email@example.com"]

  spec.summary = "Multi-channel notification system for Rails"
  spec.description = "A robust notification system supporting Email, SMS, Telegram, and WhatsApp channels with retry logic and template support"
  spec.homepage = "https://github.com/yourusername/solid_notify"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 2.7.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir.chdir(__dir__) do
    `git ls-files -z`.split("\x0").reject do |f|
      (f == __FILE__) || f.match(%r{\A(?:(?:test|spec|features)/|\.(?:git|travis|circleci)|appveyor)})
    end
  end
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  spec.add_dependency "rails", ">= 6.1"
  spec.add_dependency "activerecord", ">= 6.1"
  spec.add_dependency "activejob", ">= 6.1"
  spec.add_dependency "activesupport", ">= 6.1"

  # Optional dependencies for adapters
  spec.add_development_dependency "twilio-ruby", "~> 6.0"
  spec.add_development_dependency "telegram-bot-ruby", "~> 1.0"
  spec.add_development_dependency "faraday", "~> 2.0"

  spec.add_development_dependency "rspec", "~> 3.12"
  spec.add_development_dependency "rspec-rails", "~> 6.0"
  spec.add_development_dependency "factory_bot_rails", "~> 6.2"
  spec.add_development_dependency "database_cleaner-active_record", "~> 2.1"
  spec.add_development_dependency "sqlite3", "~> 2.1"
  spec.add_development_dependency "rubocop", "~> 1.50"
  spec.add_development_dependency "rubocop-rails", "~> 2.19"
  spec.add_development_dependency "rubocop-rspec", "~> 2.20"
end