# frozen_string_literal: true

module SolidNotify
  class Engine < ::Rails::Engine
    isolate_namespace SolidNotify

    config.generators do |g|
      g.test_framework :rspec
      g.fixture_replacement :factory_bot, dir: "spec/factories"
    end

    initializer "solid_notify.load_app_instance_data" do |app|
      SolidNotify.configure do |config|
        # Load configuration from Rails credentials if available
        if app.credentials.solid_notify.present?
          configure_from_credentials(config, app.credentials.solid_notify)
        end
      end
    end

    initializer "solid_notify.append_migrations" do |app|
      unless app.root.to_s.match?(root.to_s)
        config.paths["db/migrate"].expanded.each do |expanded_path|
          app.config.paths["db/migrate"] << expanded_path
        end
      end
    end

    initializer "solid_notify.active_job_queue" do |app|
      ActiveSupport.on_load(:active_job) do
        if SolidNotify.configuration.queue_name
          require "solid_notify/delivery_job"
          SolidNotify::NotificationDeliveryJob.queue_as SolidNotify.configuration.queue_name
        end
      end
    end

    private

    def configure_from_credentials(config, credentials)
      # Email configuration
      if credentials.email.present?
        config.adapters.email.from_address = credentials.email[:from_address] if credentials.email[:from_address]
        config.adapters.email.smtp_settings = credentials.email[:smtp_settings] if credentials.email[:smtp_settings]
      end

      # SMS configuration
      if credentials.sms.present?
        config.adapters.sms.account_sid = credentials.sms[:account_sid] if credentials.sms[:account_sid]
        config.adapters.sms.auth_token = credentials.sms[:auth_token] if credentials.sms[:auth_token]
        config.adapters.sms.from_number = credentials.sms[:from_number] if credentials.sms[:from_number]
      end

      # Telegram configuration
      if credentials.telegram.present?
        config.adapters.telegram.bot_token = credentials.telegram[:bot_token] if credentials.telegram[:bot_token]
      end

      # WhatsApp configuration
      if credentials.whatsapp.present?
        config.adapters.whatsapp.api_key = credentials.whatsapp[:api_key] if credentials.whatsapp[:api_key]
        config.adapters.whatsapp.from_number = credentials.whatsapp[:from_number] if credentials.whatsapp[:from_number]
      end
    end
  end
end