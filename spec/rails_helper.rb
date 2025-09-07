# frozen_string_literal: true

require 'spec_helper'

ENV['RAILS_ENV'] ||= 'test'

begin
  require File.expand_path('../../config/environment', __FILE__)
rescue LoadError
  # We're not in a full Rails app, so set up a minimal environment
  require 'active_record'
  require 'active_job'
  require 'action_mailer'
  require 'active_support/cache'
  require 'active_support/string_inquirer'
  require 'pathname'

  # Create a minimal Rails shim for tests that still expect Rails
  module Rails
    class << self
      def env
        @env ||= ActiveSupport::StringInquirer.new('test')
      end
      
      def root
        @root ||= Pathname.new(File.expand_path('../..', __dir__))
      end
      
      def cache
        @cache ||= ActiveSupport::Cache::MemoryStore.new
      end
      
      def logger
        @logger ||= begin
          logger = ::Logger.new($stdout)
          def logger.tagged(*tags)
            yield
          end
          logger
        end
      end
    end
  end

  ActiveRecord::Base.establish_connection(
    adapter: 'sqlite3',
    database: ':memory:'
  )
  
  # Run the migration
  ActiveRecord::Schema.define do
    create_table :solid_notifications do |t|
      t.string :recipient, null: false
      t.string :channel, null: false
      t.text :message
      t.string :template
      t.json :template_data
      t.string :status, default: "pending"
      t.text :error_message
      t.integer :retry_count, default: 0
      t.string :external_id
      t.json :delivery_metadata
      t.string :idempotency_key
      t.string :priority, default: "normal"
      t.datetime :delivered_at
      t.datetime :failed_at
      t.timestamps
    end
    
    add_index :solid_notifications, [:status, :created_at], name: "index_solid_notifications_on_status_and_created_at"
    add_index :solid_notifications, :recipient, name: "index_solid_notifications_on_recipient"
    add_index :solid_notifications, :idempotency_key, unique: true, name: "index_solid_notifications_on_idempotency_key"
    add_index :solid_notifications, :external_id, name: "index_solid_notifications_on_external_id"
    add_index :solid_notifications, :channel, name: "index_solid_notifications_on_channel"
    add_index :solid_notifications, [:recipient, :channel], name: "index_solid_notifications_on_recipient_and_channel"
  end
end

# require 'rspec/rails'  # Skip this for gem testing
require 'database_cleaner/active_record'

RSpec.configure do |config|
  # Database cleaner
  config.before(:suite) do
    DatabaseCleaner.strategy = :transaction
    DatabaseCleaner.clean_with(:truncation)
  end

  config.around(:each) do |example|
    DatabaseCleaner.cleaning do
      example.run
    end
  end
end