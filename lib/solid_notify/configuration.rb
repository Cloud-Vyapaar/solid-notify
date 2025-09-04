# frozen_string_literal: true

require "ostruct"

module SolidNotify
  class Configuration
    attr_accessor :max_retries, :retry_delays, :queue_name, :rate_limits,
                  :webhook_security, :retention_period, :template_paths,
                  :circuit_breaker_threshold, :circuit_breaker_timeout,
                  :dead_letter_threshold, :notify_on_dead_letter, :admin_emails

    attr_reader :adapters, :channel_settings

    def initialize
      @max_retries = 5
      @retry_delays = [0, 3, 30, 300, 1800]
      @queue_name = "notifications"
      @circuit_breaker_threshold = 5 # failures before opening circuit
      @circuit_breaker_timeout = 5.minutes
      @dead_letter_threshold = 10 # max retries before dead letter
      @notify_on_dead_letter = true
      @admin_emails = []
      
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
      
      @channel_settings = {
        email: RetryStrategy.new(max_retries: 3, backoff: :exponential),
        sms: RetryStrategy.new(max_retries: 5, backoff: :exponential_with_jitter),
        telegram: RetryStrategy.new(max_retries: 3, backoff: :linear),
        whatsapp: RetryStrategy.new(max_retries: 4, backoff: :exponential)
      }
    end

    class RetryStrategy
      attr_accessor :max_retries, :backoff, :base_interval, :max_interval,
                    :multiplier, :randomization_factor

      def initialize(max_retries: 5, backoff: :exponential, base_interval: 1,
                     max_interval: 3600, multiplier: 2, randomization_factor: 0.2)
        @max_retries = max_retries
        @backoff = backoff
        @base_interval = base_interval
        @max_interval = max_interval
        @multiplier = multiplier
        @randomization_factor = randomization_factor
      end

      def calculate_wait_time(attempt)
        case backoff
        when :exponential
          exponential_backoff(attempt)
        when :exponential_with_jitter
          exponential_backoff_with_jitter(attempt)
        when :linear
          linear_backoff(attempt)
        when :constant
          base_interval
        else
          base_interval
        end
      end

      private

      def exponential_backoff(attempt)
        [base_interval * (multiplier ** (attempt - 1)), max_interval].min
      end

      def exponential_backoff_with_jitter(attempt)
        base = exponential_backoff(attempt)
        add_jitter(base)
      end

      def linear_backoff(attempt)
        [base_interval * attempt, max_interval].min
      end

      def add_jitter(value)
        min = value * (1 - randomization_factor)
        max = value * (1 + randomization_factor)
        rand(min..max)
      end
    end

    class EmailConfig
      attr_accessor :delivery_method, :smtp_settings, :from_address,
                    :reply_to, :return_path, :retry_strategy

      def initialize
        @delivery_method = :smtp
        @smtp_settings = {}
        @from_address = "notifications@example.com"
        @reply_to = nil
        @return_path = nil
        @retry_strategy = RetryStrategy.new(max_retries: 3)
      end
    end

    class SmsConfig
      attr_accessor :provider, :account_sid, :auth_token, :from_number,
                    :webhook_url, :status_callback_url, :rate_limit, :retry_strategy

      def initialize
        @provider = :twilio
        @account_sid = nil
        @auth_token = nil
        @from_number = nil
        @webhook_url = nil
        @status_callback_url = nil
        @rate_limit = 1 # messages per second
        @retry_strategy = RetryStrategy.new(max_retries: 5, backoff: :exponential_with_jitter)
      end
    end

    class TelegramConfig
      attr_accessor :bot_token, :api_url, :parse_mode, :disable_notification,
                    :timeout, :max_message_length, :retry_strategy

      def initialize
        @bot_token = nil
        @api_url = "https://api.telegram.org"
        @parse_mode = "Markdown"
        @disable_notification = false
        @timeout = 30
        @max_message_length = 4096
        @retry_strategy = RetryStrategy.new(max_retries: 3, backoff: :linear)
      end
    end

    class WhatsappConfig
      attr_accessor :provider, :api_key, :api_url, :from_number,
                    :webhook_url, :template_namespace, :rate_limit, :retry_strategy

      def initialize
        @provider = :twilio
        @api_key = nil
        @api_url = nil
        @from_number = nil
        @webhook_url = nil
        @template_namespace = nil
        @rate_limit = 10 # messages per second
        @retry_strategy = RetryStrategy.new(max_retries: 4, backoff: :exponential)
      end
    end
  end
end