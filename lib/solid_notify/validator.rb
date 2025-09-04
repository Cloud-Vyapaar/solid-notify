# frozen_string_literal: true

module SolidNotify
  class Validator
    class << self
      def valid_email?(email)
        return false if email.blank?
        URI::MailTo::EMAIL_REGEXP.match?(email)
      end

      def valid_phone?(phone)
        return false if phone.blank?
        # E.164 format validation
        phone.match?(/\A\+?[1-9]\d{1,14}\z/)
      end

      def valid_telegram_id?(id)
        return false if id.blank?
        # Telegram chat IDs can be negative (for groups) or positive (for users)
        id.to_s.match?(/\A-?\d+\z/)
      end

      def valid_whatsapp_number?(number)
        # WhatsApp uses E.164 format
        valid_phone?(number)
      end

      def normalize_phone(phone)
        return nil if phone.blank?
        
        # Remove all non-digit characters except the leading +
        normalized = phone.gsub(/[^\d+]/, "")
        
        # Ensure it starts with a +
        normalized = "+#{normalized}" unless normalized.start_with?("+")
        
        # Validate the normalized number
        valid_phone?(normalized) ? normalized : nil
      end

      def normalize_email(email)
        return nil if email.blank?
        
        normalized = email.strip.downcase
        valid_email?(normalized) ? normalized : nil
      end

      def validate_template_data(data)
        return {} if data.nil?
        
        unless data.is_a?(Hash)
          raise ValidationError, "Template data must be a Hash"
        end
        
        # Convert symbol keys to strings for consistency
        data.deep_stringify_keys
      end

      def validate_message_length(message, max_length)
        return true if max_length.nil?
        return true if message.nil?
        
        message.length <= max_length
      end

      def sanitize_message(message, channel)
        return nil if message.nil?
        
        case channel.to_s
        when "telegram"
          # Escape special characters for Telegram Markdown
          message.gsub(/([_*\[\]()~`>#+=|{}.!-])/, '\\\\\1')
        when "email"
          # For email, we'll handle HTML escaping in the template
          message
        else
          message
        end
      end
    end
  end
end