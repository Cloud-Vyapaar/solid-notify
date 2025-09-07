# frozen_string_literal: true

module SolidNotify
  class NotificationDeliveryJob < ActiveJob::Base
    queue_as do
      notification = Notification.find_by(id: arguments.first)
      notification&.priority == "high" ? :high_priority_notifications : :notifications
    end

    # Custom retry with exponential backoff and jitter
    retry_on StandardError, wait: :custom_wait_time, attempts: :max_retry_attempts do |job, error|
      notification = Notification.find(job.arguments.first)
      notification.increment!(:retry_count)
      
      # Check if we've hit the dead letter threshold
      if notification.retry_count >= job.max_retry_attempts
        job.send_to_dead_letter_queue(notification, error)
      else
        notification.update!(
          status: "retry_scheduled",
          delivery_metadata: notification.metadata.merge(
            last_error: error.message,
            last_error_at: Time.current,
            job_id: job.job_id
          )
        )
      end
    end

    discard_on ActiveRecord::RecordNotFound
    discard_on SolidNotify::PermanentFailureError

    def perform(notification_id, options = {})
      notification = Notification.find(notification_id)
      
      return if notification.delivered? || notification.cancelled?
      
      # Check circuit breaker before processing
      if circuit_breaker_open?(notification.channel)
        reschedule_for_circuit_breaker(notification)
        return
      end
      
      notification.update!(
        status: "processing",
        delivery_metadata: notification.metadata.merge(
          processing_started_at: Time.current,
          attempt: notification.retry_count + 1
        )
      )
      
      adapter = adapter_for(notification.channel)
      
      instrument_delivery(notification) do
        result = adapter.deliver(notification)
        handle_delivery_result(notification, result)
      end
    rescue SolidNotify::RateLimitError => e
      handle_rate_limit(notification, e)
    rescue SolidNotify::TemporaryFailureError => e
      handle_temporary_failure(notification, e)
      raise # Let Active Job handle the retry
    rescue => e
      handle_delivery_failure(notification, e)
      raise # Let Active Job handle the retry
    end

    private

    def custom_wait_time(executions)
      # Exponential backoff with jitter
      # Base: 2^executions seconds, with 20% jitter, max 1 hour
      base_wait = 2**(executions - 1)
      jitter = base_wait * (0.9 + rand * 0.2) # +10% to +30% jitter to maintain exponential growth
      [jitter, 3600].min.seconds
    end

    def max_retry_attempts
      config = SolidNotify.configuration
      notification = Notification.find_by(id: arguments.first)
      return config.max_retries unless notification
      
      # Allow per-channel retry configuration
      channel_config = config.channel_settings[notification.channel.to_sym]
      channel_config&.dig(:max_retries) || config.max_retries
    end

    def circuit_breaker_open?(channel)
      key = "solid_notify:circuit_breaker:#{channel}"
      failures = SolidNotify::RailsCompat.cache.read(key) || 0
      failures >= SolidNotify.configuration.circuit_breaker_threshold
    end

    def reschedule_for_circuit_breaker(notification)
      notification.update!(
        status: "circuit_breaker_open",
        delivery_metadata: notification.metadata.merge(
          circuit_breaker_opened_at: Time.current
        )
      )
      
      # Reschedule for when circuit breaker resets (default 5 minutes)
      self.class.set(wait: 5.minutes).perform_later(notification.id)
    end

    def record_provider_failure(channel)
      key = "solid_notify:circuit_breaker:#{channel}"
      failures = SolidNotify::RailsCompat.cache.read(key) || 0
      SolidNotify::RailsCompat.cache.write(key, failures + 1, expires_in: 5.minutes)
    end

    def reset_circuit_breaker(channel)
      SolidNotify::RailsCompat.cache.delete("solid_notify:circuit_breaker:#{channel}")
    end

    def send_to_dead_letter_queue(notification, error)
      notification.mark_as_failed!(
        error_message: "Moved to dead letter queue: #{error.message}",
        metadata: notification.metadata.merge(
          dead_letter_at: Time.current,
          final_error: error.class.name
        )
      )
      
      # Enqueue to dead letter queue for manual review
      DeadLetterJob.perform_later(notification.id)
      
      ActiveSupport::Notifications.instrument(
        "dead_letter.solid_notify",
        notification_id: notification.id,
        channel: notification.channel,
        error: error.message
      )
    end

    def adapter_for(channel)
      case channel
      when "email"
        require_adapter("email")
        Adapters::EmailAdapter.new
      when "sms"
        require_adapter("sms")
        Adapters::SmsAdapter.new
      when "telegram"
        require_adapter("telegram")
        Adapters::TelegramAdapter.new
      when "whatsapp"
        require_adapter("whatsapp")
        Adapters::WhatsappAdapter.new
      else
        raise UnsupportedChannelError, "Unsupported channel: #{channel}"
      end
    end

    def require_adapter(name)
      require "solid_notify/adapters/#{name}_adapter"
    rescue LoadError => e
      raise AdapterError, "Could not load #{name} adapter: #{e.message}"
    end

    def instrument_delivery(notification)
      ActiveSupport::Notifications.instrument(
        "deliver.solid_notify",
        channel: notification.channel,
        recipient: notification.recipient,
        notification_id: notification.id
      ) do
        yield
      end
    end

    def handle_delivery_result(notification, result)
      case result[:status]
      when :success
        notification.mark_as_delivered!(
          delivered_at: Time.current,
          external_id: result[:external_id],
          metadata: notification.metadata.merge(result[:metadata] || {})
        )
        reset_circuit_breaker(notification.channel)
      when :failure
        handle_delivery_failure(notification, result[:error])
      when :partial
        notification.update!(
          status: "partially_delivered",
          delivery_metadata: notification.metadata.merge(result[:metadata] || {})
        )
      end
    end

    def handle_delivery_failure(notification, error)
      record_provider_failure(notification.channel)
      
      notification.update!(
        status: "failed",
        error_message: error.message,
        delivery_metadata: notification.metadata.merge(
          error_class: error.class.name,
          failed_at: Time.current,
          backtrace: error.backtrace&.first(5)
        )
      )
      
      SolidNotify::RailsCompat.logger.error(
        "SolidNotify delivery failed for notification #{notification.id}: " \
        "#{error.class} - #{error.message}"
      )
    end

    def handle_rate_limit(notification, error)
      wait_time = error.retry_after || 60.seconds
      
      notification.update!(
        status: "rate_limited",
        delivery_metadata: notification.metadata.merge(
          rate_limited_at: Time.current,
          retry_after: wait_time
        )
      )
      
      self.class.set(wait: wait_time).perform_later(notification.id)
      
      SolidNotify::RailsCompat.logger.info(
        "Rate limited for notification #{notification.id}, " \
        "retrying after #{wait_time} seconds"
      )
    end

    def handle_temporary_failure(notification, error)
      notification.update!(
        status: "temporary_failure",
        error_message: error.message,
        delivery_metadata: notification.metadata.merge(
          temporary_failure_at: Time.current
        )
      )
    end
  end
end