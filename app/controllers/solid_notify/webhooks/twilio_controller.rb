# frozen_string_literal: true

require "base64"
require "openssl"

module SolidNotify
  module Webhooks
    class TwilioController < WebhooksController
      def status
        process_status_callback
        head :no_content
      end
      
      private
      
      def process_status_callback
        message_sid = params[:MessageSid] || params[:SmsSid]
        message_status = params[:MessageStatus] || params[:SmsStatus]
        
        return unless message_sid.present?
        
        notification = find_notification_by_external_id(message_sid)
        return unless notification
        
        update_notification_status(notification, message_status)
        log_webhook("twilio", webhook_params)
        
        instrument_webhook(notification, message_status)
      end
      
      def find_notification_by_external_id(sid)
        Notification.find_by(external_id: sid) ||
          Notification.where("delivery_metadata->>'sid' = ?", sid).first ||
          Notification.where("delivery_metadata->'sids' ? :sid", sid: sid).first
      end
      
      def update_notification_status(notification, status)
        case status.downcase
        when "delivered", "sent", "receiving"
          notification.update!(
            status: "delivered",
            delivered_at: Time.current,
            metadata: notification.metadata.merge(
              twilio_status: status,
              updated_at: Time.current
            )
          )
        when "failed", "undelivered"
          notification.update!(
            status: "failed",
            failed_at: Time.current,
            error_message: params[:ErrorMessage] || "Delivery failed",
            metadata: notification.metadata.merge(
              twilio_status: status,
              error_code: params[:ErrorCode],
              updated_at: Time.current
            )
          )
        when "queued", "sending"
          notification.update!(
            status: "processing",
            metadata: notification.metadata.merge(
              twilio_status: status,
              updated_at: Time.current
            )
          )
        end
      end
      
      def verify_webhook_signature
        return true unless signature_verification_enabled?
        
        auth_token = fetch_auth_token
        return render_unauthorized unless auth_token
        
        signature = request.headers["X-Twilio-Signature"]
        return render_unauthorized unless signature.present?
        
        url = request.original_url
        post_data = request.POST.sort.to_h
        
        expected_signature = compute_signature(auth_token, url, post_data)
        
        unless secure_compare(signature, expected_signature)
          render_unauthorized
        end
      end
      
      def fetch_auth_token
        SolidNotify.configuration.adapters.sms&.auth_token ||
          SolidNotify.configuration.adapters.whatsapp&.auth_token
      end
      
      def compute_signature(auth_token, url, params)
        data = url + params.sort.map { |k, v| "#{k}#{v}" }.join
        
        Base64.strict_encode64(
          OpenSSL::HMAC.digest("sha1", auth_token, data)
        )
      end
      
      def secure_compare(a, b)
        return false unless a.bytesize == b.bytesize
        
        l = a.unpack("C*")
        r = 0
        b.each_byte.with_index { |byte, i| r |= byte ^ l[i] }
        r == 0
      end
      
      def webhook_params
        params.permit(
          :MessageSid, :SmsSid, :MessageStatus, :SmsStatus,
          :To, :From, :Body, :NumMedia, :ErrorCode, :ErrorMessage,
          :AccountSid, :ApiVersion
        ).to_h
      end
      
      def instrument_webhook(notification, status)
        ActiveSupport::Notifications.instrument(
          "webhook.solid_notify",
          provider: "twilio",
          notification_id: notification.id,
          status: status,
          channel: notification.channel
        )
      end
      
      def render_unauthorized
        render json: { error: "Invalid signature" }, status: :unauthorized
      end
    end
  end
end