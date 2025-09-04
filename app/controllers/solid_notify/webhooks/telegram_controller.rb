# frozen_string_literal: true

module SolidNotify
  module Webhooks
    class TelegramController < WebhooksController
      def update
        process_telegram_update
        head :ok
      end
      
      private
      
      def process_telegram_update
        update_data = params[:telegram_webhook] || params
        
        if update_data[:message].present?
          process_message_update(update_data[:message])
        elsif update_data[:callback_query].present?
          process_callback_query(update_data[:callback_query])
        end
        
        log_webhook("telegram", sanitized_update(update_data))
      end
      
      def process_message_update(message)
        # Handle incoming messages (for bot interactions)
        chat_id = message.dig(:chat, :id)
        text = message[:text]
        
        return unless chat_id && text
        
        # Store chat ID for future use if it's a /start command
        if text == "/start"
          store_chat_id(message[:from], chat_id)
        end
        
        instrument_webhook_event("message_received", {
          chat_id: chat_id,
          from_id: message.dig(:from, :id)
        })
      end
      
      def process_callback_query(callback_query)
        # Handle button callbacks
        callback_data = callback_query[:data]
        message_id = callback_query.dig(:message, :message_id)
        
        if callback_data && message_id
          notification = find_notification_by_message_id(message_id)
          
          if notification
            notification.update!(
              metadata: notification.metadata.merge(
                callback_data: callback_data,
                callback_received_at: Time.current
              )
            )
            
            instrument_webhook_event("callback_received", {
              notification_id: notification.id,
              callback_data: callback_data
            })
          end
        end
        
        # Answer callback to remove loading state
        answer_callback_query(callback_query[:id])
      end
      
      def find_notification_by_message_id(message_id)
        Notification.where(
          "delivery_metadata->>'message_id' = ?",
          message_id.to_s
        ).first
      end
      
      def store_chat_id(from_user, chat_id)
        # This could store the chat_id for the user for future notifications
        # Implementation depends on your user model
        Rails.logger.info(
          "Telegram chat initiated - User: #{from_user[:username]}, Chat ID: #{chat_id}"
        )
      end
      
      def answer_callback_query(callback_query_id)
        # Send acknowledgment to Telegram
        bot_token = SolidNotify.configuration.adapters.telegram.bot_token
        return unless bot_token
        
        uri = URI("https://api.telegram.org/bot#{bot_token}/answerCallbackQuery")
        
        Net::HTTP.post_form(uri, {
          callback_query_id: callback_query_id,
          text: "Received"
        })
      rescue => e
        Rails.logger.error("Failed to answer callback query: #{e.message}")
      end
      
      def verify_webhook_signature
        # Telegram doesn't use signatures, but you should verify
        # the webhook URL contains your secret token
        return true unless signature_verification_enabled?
        
        secret_token = params[:secret_token] || request.headers["X-Telegram-Bot-Token"]
        expected_token = SolidNotify.configuration.adapters.telegram.webhook_token
        
        return true unless expected_token.present?
        
        unless secure_compare(secret_token.to_s, expected_token)
          render json: { error: "Invalid token" }, status: :unauthorized
        end
      end
      
      def secure_compare(a, b)
        return false unless a.bytesize == b.bytesize
        
        l = a.unpack("C*")
        r = 0
        b.each_byte.with_index { |byte, i| r |= byte ^ l[i] }
        r == 0
      end
      
      def sanitized_update(update_data)
        # Remove sensitive information
        update_data.deep_dup.tap do |data|
          if data.dig(:message, :from, :phone_number)
            data[:message][:from][:phone_number] = "[REDACTED]"
          end
          if data.dig(:message, :contact)
            data[:message][:contact] = "[CONTACT_REDACTED]"
          end
        end
      end
      
      def instrument_webhook_event(event_type, payload = {})
        ActiveSupport::Notifications.instrument(
          "webhook.solid_notify",
          { provider: "telegram", event: event_type }.merge(payload)
        )
      end
    end
  end
end