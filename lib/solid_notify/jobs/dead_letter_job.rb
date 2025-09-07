# frozen_string_literal: true

module SolidNotify
  class DeadLetterJob < ActiveJob::Base
    queue_as :dead_letter_notifications

    def perform(notification_id)
      notification = Notification.find(notification_id)
      
      ActiveSupport::Notifications.instrument(
        "dead_letter_processing.solid_notify",
        notification_id: notification.id,
        channel: notification.channel,
        recipient: notification.recipient
      ) do
        # Log to dead letter storage for manual intervention
        log_to_dead_letter_storage(notification)
        
        # Notify administrators if configured
        notify_administrators(notification) if SolidNotify.configuration.notify_on_dead_letter
        
        # Mark notification with dead letter status
        notification.update!(
          status: "dead_letter",
          delivery_metadata: notification.metadata.merge(
            dead_letter_processed_at: Time.current,
            requires_manual_intervention: true
          )
        )
      end
    end

    private

    def log_to_dead_letter_storage(notification)
      SolidNotify::RailsCompat.logger.tagged("DeadLetter", "SolidNotify") do
        SolidNotify::RailsCompat.logger.error({
          event: "dead_letter_notification",
          notification_id: notification.id,
          channel: notification.channel,
          recipient: notification.recipient,
          retry_count: notification.retry_count,
          error_message: notification.error_message,
          metadata: notification.metadata,
          created_at: notification.created_at,
          failed_at: notification.failed_at || Time.current
        }.to_json)
      end
    end

    def notify_administrators(notification)
      return unless admin_emails.present?

      AdminNotificationMailer.dead_letter_notification(
        notification: notification,
        admin_emails: admin_emails
      ).deliver_later
    rescue => e
      SolidNotify::RailsCompat.logger.error("Failed to notify administrators about dead letter: #{e.message}")
    end

    def admin_emails
      SolidNotify.configuration.admin_emails
    end
  end
end