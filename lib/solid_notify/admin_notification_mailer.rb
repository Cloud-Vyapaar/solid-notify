# frozen_string_literal: true

module SolidNotify
  class AdminNotificationMailer < (defined?(ApplicationMailer) ? ApplicationMailer : ActionMailer::Base)
    def dead_letter_notification(notification:, admin_emails:)
      @notification = notification
      @admin_emails = admin_emails

      mail(
        to: admin_emails,
        subject: "[SolidNotify] Dead Letter Notification - #{notification.channel}",
        from: SolidNotify.configuration.adapters.email.from_address
      )
    end
  end
end