# frozen_string_literal: true

module SolidNotify
  module Instrumentation
    EVENTS = {
      # Delivery events
      "deliver.solid_notify" => "Notification delivery attempt",
      "delivered.solid_notify" => "Notification successfully delivered",
      "retry.solid_notify" => "Notification retry attempt",
      "failure.solid_notify" => "Notification delivery failed",
      "dead_letter.solid_notify" => "Notification sent to dead letter queue",
      
      # Webhook events
      "webhook.solid_notify" => "Webhook received",
      "webhook_processed.solid_notify" => "Webhook successfully processed",
      "webhook_failed.solid_notify" => "Webhook processing failed",
      
      # Template events
      "template_render.solid_notify" => "Template rendering",
      "template_cached.solid_notify" => "Template cached",
      "template_error.solid_notify" => "Template rendering error",
      
      # Circuit breaker events
      "circuit_breaker.solid_notify" => "Circuit breaker state change",
      "circuit_opened.solid_notify" => "Circuit breaker opened",
      "circuit_closed.solid_notify" => "Circuit breaker closed",
      
      # Performance events
      "slow_delivery.solid_notify" => "Slow notification delivery",
      "queue_depth.solid_notify" => "Queue depth measurement",
      
      # System events
      "health_check.solid_notify" => "Health check performed"
    }.freeze
    
    class << self
      def instrument(event_name, payload = {}, &block)
        full_event_name = normalize_event_name(event_name)
        
        # Add standard metadata
        enhanced_payload = enhance_payload(payload)
        
        if block_given?
          ActiveSupport::Notifications.instrument(full_event_name, enhanced_payload, &block)
        else
          ActiveSupport::Notifications.instrument(full_event_name, enhanced_payload)
        end
      end
      
      def subscribe(event_pattern = /solid_notify$/, &block)
        ActiveSupport::Notifications.subscribe(event_pattern) do |*args|
          event = ActiveSupport::Notifications::Event.new(*args)
          block.call(event) if block_given?
        end
      end
      
      def subscribe_to_all(&block)
        subscribe(/solid_notify$/, &block)
      end
      
      def unsubscribe(subscriber)
        ActiveSupport::Notifications.unsubscribe(subscriber)
      end
      
      # Convenience methods for common events
      
      def delivery_started(notification)
        instrument("deliver", {
          notification_id: notification.id,
          channel: notification.channel,
          recipient: mask_recipient(notification.recipient),
          template: notification.template,
          retry_count: notification.retry_count
        })
      end
      
      def delivery_completed(notification, success: true, duration: nil, metadata: {})
        event = success ? "delivered" : "failure"
        
        instrument(event, {
          notification_id: notification.id,
          channel: notification.channel,
          recipient: mask_recipient(notification.recipient),
          success: success,
          duration_ms: duration,
          retry_count: notification.retry_count,
          metadata: metadata
        })
      end
      
      def retry_scheduled(notification, wait_time: nil, reason: nil)
        instrument("retry", {
          notification_id: notification.id,
          channel: notification.channel,
          retry_count: notification.retry_count + 1,
          wait_time: wait_time,
          reason: reason
        })
      end
      
      def webhook_received(provider, path, params = {})
        instrument("webhook", {
          provider: provider,
          path: path,
          params_count: params.keys.count,
          timestamp: Time.current
        })
      end
      
      def template_rendered(channel, template_name, duration: nil, cached: false)
        instrument("template_render", {
          channel: channel,
          template: template_name,
          duration_ms: duration,
          cached: cached,
          locale: I18n.locale
        })
      end
      
      def circuit_breaker_state_changed(channel, from_state, to_state)
        instrument("circuit_breaker", {
          channel: channel,
          from_state: from_state,
          to_state: to_state,
          timestamp: Time.current
        })
        
        # Also send specific events for opens/closes
        case to_state
        when :open
          instrument("circuit_opened", { channel: channel })
        when :closed
          instrument("circuit_closed", { channel: channel })
        end
      end
      
      def slow_delivery_detected(notification, duration)
        instrument("slow_delivery", {
          notification_id: notification.id,
          channel: notification.channel,
          duration_ms: duration,
          threshold_ms: slow_delivery_threshold
        })
      end
      
      def health_check_performed(status, checks = {})
        instrument("health_check", {
          status: status,
          checks: checks,
          timestamp: Time.current
        })
      end
      
      private
      
      def normalize_event_name(event_name)
        return event_name if event_name.include?(".")
        "#{event_name}.solid_notify"
      end
      
      def enhance_payload(payload)
        {
          timestamp: Time.current.iso8601,
          thread_id: Thread.current.object_id,
          process_id: Process.pid
        }.merge(payload)
      end
      
      def mask_recipient(recipient)
        return nil unless recipient
        
        case recipient
        when /@/
          # Email
          parts = recipient.split("@")
          "#{parts[0][0..1]}***@#{parts[1]}"
        when /^\+?\d/
          # Phone number
          "#{recipient[0..3]}***#{recipient[-2..]}"
        else
          # Other
          "#{recipient[0..2]}***"
        end
      end
      
      def slow_delivery_threshold
        SolidNotify.configuration.slow_delivery_threshold || 5000 # 5 seconds default
      end
    end
    
    # Subscriber for logging events
    class LogSubscriber < ActiveSupport::LogSubscriber
      def deliver(event)
        debug do
          "Delivering notification ##{event.payload[:notification_id]} " \
          "via #{event.payload[:channel]} to #{event.payload[:recipient]}"
        end
      end
      
      def delivered(event)
        info do
          "Delivered notification ##{event.payload[:notification_id]} " \
          "via #{event.payload[:channel]} in #{event.duration.round(2)}ms"
        end
      end
      
      def failure(event)
        error do
          "Failed to deliver notification ##{event.payload[:notification_id]} " \
          "via #{event.payload[:channel]}: #{event.payload[:metadata][:error]}"
        end
      end
      
      def retry(event)
        warn do
          "Retrying notification ##{event.payload[:notification_id]} " \
          "(attempt #{event.payload[:retry_count]}) in #{event.payload[:wait_time]}s"
        end
      end
      
      def dead_letter(event)
        error do
          "Notification ##{event.payload[:notification_id]} sent to dead letter queue"
        end
      end
      
      def circuit_opened(event)
        error do
          "Circuit breaker opened for #{event.payload[:channel]} channel"
        end
      end
      
      def slow_delivery(event)
        warn do
          "Slow delivery detected for notification ##{event.payload[:notification_id]}: " \
          "#{event.payload[:duration_ms]}ms"
        end
      end
    end
  end
end

# Attach log subscriber
SolidNotify::Instrumentation::LogSubscriber.attach_to :solid_notify if defined?(Rails)