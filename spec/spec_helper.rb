# frozen_string_literal: true

require 'simplecov'
SimpleCov.start do
  add_filter '/spec/'
  add_filter '/vendor/'
end

$LOAD_PATH.unshift File.expand_path('../lib', __dir__)

require 'solid_notify'

require 'rspec'
require 'webmock/rspec'
require 'vcr'
require 'timecop'
require 'factory_bot'
require_relative 'factories'

# Disable real HTTP connections
WebMock.disable_net_connect!(allow_localhost: true)

# Configure VCR
VCR.configure do |config|
  config.cassette_library_dir = 'spec/vcr_cassettes'
  config.hook_into :webmock
  config.configure_rspec_metadata!
  config.allow_http_connections_when_no_cassette = false
end

RSpec.configure do |config|
  # Enable flags like --only-failures and --next-failure
  config.example_status_persistence_file_path = '.rspec_status'

  # Disable RSpec exposing methods globally on Module and main
  config.disable_monkey_patching!

  config.expect_with :rspec do |c|
    c.syntax = :expect
  end

  # Include FactoryBot methods
  config.include FactoryBot::Syntax::Methods

  # Reset SolidNotify configuration before each test
  config.before(:each) do
    SolidNotify.configuration = SolidNotify::Configuration.new
    Timecop.return
  end

  # Clean up after VCR
  config.after(:each) do
    VCR.eject_cassette
  end
end