# frozen_string_literal: true

require "securerandom"

module SolidNotify
  class Notification < ActiveRecord::Base
    self.table_name = "solid_notifications"

    CHANNELS = %w[email sms telegram whatsapp].freeze
    STATUSES = %w[pending processing delivered failed cancelled dead_letter rate_limited circuit_breaker_open temporary_failure retry_scheduled partially_delivered].freeze

    validates :recipient, presence: true
    validates :channel, presence: true, inclusion: { in: CHANNELS }
    validates :status, inclusion: { in: STATUSES }
    validates :idempotency_key, uniqueness: { allow_nil: true }
    validate :validate_recipient_format

    before_validation :set_defaults
    before_create :generate_idempotency_key

    scope :pending, -> { where(status: "pending") }
    scope :delivered, -> { where(status: "delivered") }
    scope :failed, -> { where(status: "failed") }
    scope :recent, -> { order(created_at: :desc) }
    scope :for_recipient, ->(recipient) { where(recipient: recipient) }
    scope :for_channel, ->(channel) { where(channel: channel) }

    def delivered?
      status == "delivered"
    end

    def failed?
      status == "failed"
    end

    def pending?
      status == "pending"
    end

    def metadata
      delivery_metadata || {}
    end

    def metadata=(value)
      self.delivery_metadata = value
    end

    def mark_as_delivered!(external_id: nil, metadata: {}, delivered_at: nil)
      attributes = {
        status: "delivered",
        external_id: external_id,
        delivery_metadata: (delivery_metadata || {}).merge(metadata)
      }
      # Add delivered_at to attributes if column exists
      attributes[:delivered_at] = delivered_at || Time.current if respond_to?(:delivered_at=)
      update!(attributes)
    end

    def mark_as_failed!(error_message:, metadata: {})
      increment(:retry_count)
      
      if retry_count >= max_retries
        attributes = {
          status: "failed",
          error_message: error_message,
          delivery_metadata: (delivery_metadata || {}).merge(metadata)
        }
        # Add failed_at to attributes if column exists
        attributes[:failed_at] = Time.current if respond_to?(:failed_at=)
        update!(attributes)
      else
        attributes = {
          status: "pending",
          error_message: error_message,
          delivery_metadata: (delivery_metadata || {}).merge(metadata),
          retry_count: retry_count
        }
        update!(attributes)
      end
    end

    def should_retry?
      retry_count < max_retries && !delivered? && !cancelled?
    end

    def cancelled?
      status == "cancelled"
    end

    def cancel!
      update!(status: "cancelled") if pending?
    end

    def retry_delay
      delays = SolidNotify.configuration.retry_delays
      delays[retry_count] || delays.last
    end

    private

    def set_defaults
      self.status ||= "pending"
      self.retry_count ||= 0
      self.delivery_metadata ||= {}
    end

    def generate_idempotency_key
      self.idempotency_key ||= SecureRandom.uuid
    end

    def validate_recipient_format
      return if recipient.blank?

      case channel
      when "email"
        errors.add(:recipient, "must be a valid email address") unless valid_email?
      when "sms", "whatsapp"
        errors.add(:recipient, "must be a valid phone number") unless valid_phone?
      when "telegram"
        errors.add(:recipient, "must be a valid Telegram chat ID") unless valid_telegram_id?
      end
    end

    def valid_email?
      URI::MailTo::EMAIL_REGEXP.match?(recipient)
    end

    def valid_phone?
      recipient.match?(/\A\+?[1-9]\d{1,14}\z/)
    end

    def valid_telegram_id?
      recipient.match?(/\A-?\d+\z/)
    end

    def max_retries
      SolidNotify.configuration.max_retries
    end
  end
end