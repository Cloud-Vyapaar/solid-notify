# frozen_string_literal: true

require "ostruct"

module SolidNotify
  class Configuration
    attr_accessor :max_retries, :retry_delays, :queue_name, :rate_limits,
                  :webhook_security, :retention_period, :template_paths

    attr_reader :adapters

    def initialize
      @max_retries = 5
      @retry_delays = [0, 3, 30, 300, 1800]
      @queue_name = "notifications"
      @rate_limits = OpenStruct.new(
        per_recipient: 100,
        per_hour: 1000
      )
      @webhook_security = OpenStruct.new(
        verify_signature: true,
        allowed_ips: []
      )
      @retention_period = 90.days
      @template_paths = ["app/views/solid_notify"]
      
      @adapters = OpenStruct.new(
        email: EmailConfig.new,
        sms: SmsConfig.new,
        telegram: TelegramConfig.new,
        whatsapp: WhatsappConfig.new
      )
    end

    class EmailConfig
      attr_accessor :delivery_method, :smtp_settings, :from_address,
                    :reply_to, :return_path

      def initialize
        @delivery_method = :smtp
        @smtp_settings = {}
        @from_address = "notifications@example.com"
        @reply_to = nil
        @return_path = nil
      end
    end

    class SmsConfig
      attr_accessor :provider, :account_sid, :auth_token, :from_number,
                    :webhook_url, :status_callback_url, :rate_limit

      def initialize
        @provider = :twilio
        @account_sid = nil
        @auth_token = nil
        @from_number = nil
        @webhook_url = nil
        @status_callback_url = nil
        @rate_limit = 1 # messages per second
      end
    end

    class TelegramConfig
      attr_accessor :bot_token, :api_url, :parse_mode, :disable_notification,
                    :timeout, :max_message_length

      def initialize
        @bot_token = nil
        @api_url = "https://api.telegram.org"
        @parse_mode = "Markdown"
        @disable_notification = false
        @timeout = 30
        @max_message_length = 4096
      end
    end

    class WhatsappConfig
      attr_accessor :provider, :api_key, :api_url, :from_number,
                    :webhook_url, :template_namespace, :rate_limit

      def initialize
        @provider = :twilio
        @api_key = nil
        @api_url = nil
        @from_number = nil
        @webhook_url = nil
        @template_namespace = nil
        @rate_limit = 10 # messages per second
      end
    end
  end
end