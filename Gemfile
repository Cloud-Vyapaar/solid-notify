# frozen_string_literal: true

source "https://rubygems.org"

gemspec

gem "rake", "~> 13.0"

group :development, :test do
  gem "pry", "~> 0.14"
  gem "pry-rails", "~> 0.3"
end

group :test do
  gem "simplecov", "~> 0.22", require: false
  gem "webmock", "~> 3.18"
  gem "vcr", "~> 6.1"
  gem "timecop", "~> 0.9"
end