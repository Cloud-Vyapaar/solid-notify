# frozen_string_literal: true

module SolidNotify
  class NotificationDeliveryJob < ActiveJob::Base
    queue_as :notifications

    retry_on StandardError, wait: :exponentially_longer, attempts: 5 do |job, error|
      notification = Notification.find(job.arguments.first)
      notification.mark_as_failed!(
        error_message: "Max retries exceeded: #{error.message}",
        metadata: { job_id: job.job_id }
      )
    end

    discard_on ActiveRecord::RecordNotFound

    def perform(notification_id)
      notification = Notification.find(notification_id)
      
      return if notification.delivered? || notification.cancelled?
      
      notification.update!(status: "processing")
      
      adapter = adapter_for(notification.channel)
      
      instrument_delivery(notification) do
        result = adapter.deliver(notification)
        adapter.send(:handle_delivery_result, notification, result)
      end
    rescue => e
      handle_delivery_failure(notification, e)
      raise # Let Active Job handle the retry
    end

    private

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

    def handle_delivery_failure(notification, error)
      notification.mark_as_failed!(
        error_message: error.message,
        metadata: {
          error_class: error.class.name,
          backtrace: error.backtrace&.first(5)
        }
      )
      
      Rails.logger.error(
        "SolidNotify delivery failed for notification #{notification.id}: " \
        "#{error.class} - #{error.message}"
      )
    end
  end
end