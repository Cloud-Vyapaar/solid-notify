# frozen_string_literal: true

require 'active_support/cache'

module SolidNotify
  module RailsCompat
    module_function

    def logger
      @logger ||= begin
        if defined?(Rails) && Rails.respond_to?(:logger) && Rails.logger
          Rails.logger
        else
          base_logger = SolidNotify.logger.logger
          # Add tagged method if missing
          unless base_logger.respond_to?(:tagged)
            def base_logger.tagged(*tags)
              yield
            end
          end
          base_logger
        end
      end
    end

    def cache
      if defined?(Rails) && Rails.respond_to?(:cache) && Rails.cache
        Rails.cache
      else
        @cache ||= ActiveSupport::Cache::MemoryStore.new
      end
    end

    def environment
      if defined?(Rails) && Rails.respond_to?(:env)
        Rails.env.to_s
      else
        ENV['RAILS_ENV'] || ENV['RACK_ENV'] || 'development'
      end
    end

    def production?
      environment == 'production'
    end

    def development?
      environment == 'development'
    end

    def test?
      environment == 'test'
    end

    def staging?
      environment == 'staging'
    end

    def root
      if defined?(Rails) && Rails.respond_to?(:root)
        Rails.root
      else
        Pathname.new(File.expand_path('../../../', __dir__))
      end
    end
  end
end