# frozen_string_literal: true

require "active_support"
require "active_support/core_ext"
require "active_record"
require "active_job"
require "singleton"
require "concurrent"
require "monitor"

require_relative "solid_notify/version"
require_relative "solid_notify/configuration"
require_relative "solid_notify/errors"
require_relative "solid_notify/validator"
require_relative "solid_notify/notification"
require_relative "solid_notify/circuit_breaker"
require_relative "solid_notify/circuit_breaker_manager"
require_relative "solid_notify/jobs/notification_delivery_job"
require_relative "solid_notify/jobs/dead_letter_job"
require_relative "solid_notify/template_resolver"
require_relative "solid_notify/template_loader"
require_relative "solid_notify/template_preview"
require_relative "solid_notify/instrumentation"
require_relative "solid_notify/metrics"
require_relative "solid_notify/logger"
require_relative "solid_notify/rails_compat"
require_relative "solid_notify/performance_monitor"
require_relative "solid_notify/health_check"
require_relative "solid_notify/adapters/base"
require_relative "solid_notify/adapters/email_adapter"
require_relative "solid_notify/adapters/sms_adapter"
require_relative "solid_notify/adapters/telegram_adapter"
require_relative "solid_notify/adapters/whatsapp_adapter"
require_relative "solid_notify/admin_notification_mailer"
require_relative "solid_notify/engine" if defined?(Rails::Engine)

module SolidNotify
  class << self
    attr_accessor :configuration

    def configure
      self.configuration ||= Configuration.new
      yield(configuration) if block_given?
    end

    def notify(recipient:, message:, via:, template: nil, template_data: nil, idempotency_key: nil, metadata: {})
      notification = Notification.new(
        recipient: recipient,
        channel: via.to_s,
        message: message,
        template: template,
        template_data: template_data,
        idempotency_key: idempotency_key,
        delivery_metadata: metadata
      )

      if notification.save
        NotificationDeliveryJob.perform_later(notification.id)
        notification
      else
        raise ValidationError, notification.errors.full_messages.join(", ")
      end
    end

    def notify_batch(recipients:, message:, via:, template: nil, template_data: nil, metadata: {})
      notifications = recipients.map do |recipient|
        notify(
          recipient: recipient,
          message: message,
          via: via,
          template: template,
          template_data: template_data,
          metadata: metadata
        )
      end
      notifications
    end

    def notify_at(deliver_at, recipient:, message:, via:, **options)
      notification = notify(recipient: recipient, message: message, via: via, **options)
      NotificationDeliveryJob.set(wait_until: deliver_at).perform_later(notification.id)
      notification
    end
  end
end

SolidNotify.configure