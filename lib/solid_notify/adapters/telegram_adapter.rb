# frozen_string_literal: true

require "net/http"
require "json"

module SolidNotify
  module Adapters
    class TelegramAdapter < Base
      MAX_MESSAGE_LENGTH = 4096
      SUPPORTED_PARSE_MODES = %w[Markdown MarkdownV2 HTML].freeze
      
      def deliver(notification)
        validate_configuration!
        validate_recipient(notification.recipient)
        
        return rate_limit_error if rate_limited?(notification)
        
        chat_id = normalize_chat_id(notification.recipient)
        
        instrument("telegram.deliver", notification_id: notification.id) do
          if notification.metadata["photo"].present?
            send_photo(chat_id, notification)
          elsif notification.metadata["document"].present?
            send_document(chat_id, notification)
          else
            send_message(chat_id, notification)
          end
        end
      rescue => e
        handle_telegram_error(e)
      end
      
      def validate_recipient(recipient)
        # Telegram chat IDs can be numeric or username strings
        unless recipient.match?(/\A-?\d+\z/) || recipient.match?(/\A@[\w]+\z/)
          raise ValidationError, "Invalid Telegram chat ID or username: #{recipient}"
        end
      end
      
      def supports_templates?
        true # Supports Markdown/HTML templates
      end
      
      def supports_attachments?
        true # Supports photos, documents, etc.
      end
      
      def max_message_length
        MAX_MESSAGE_LENGTH
      end
      
      protected
      
      def adapter_config
        SolidNotify.configuration.adapters.telegram
      end
      
      def rate_limit_enabled?
        true # Telegram has rate limits
      end
      
      def rate_limit_threshold
        30 # Telegram allows ~30 messages per second
      end
      
      def rate_limit_window
        1 # 1 second
      end
      
      private
      
      def validate_configuration!
        unless configuration.bot_token.present?
          raise ConfigurationError, "Telegram bot_token not configured"
        end
      end
      
      def normalize_chat_id(recipient)
        # If it's a username, ensure it starts with @
        if recipient.match?(/\A[\w]+\z/)
          "@#{recipient}"
        else
          recipient
        end
      end
      
      def send_message(chat_id, notification)
        message_text = format_message(notification)
        
        # Split long messages
        if message_text.length > MAX_MESSAGE_LENGTH
          send_long_message(chat_id, message_text, notification)
        else
          response = telegram_request(
            "sendMessage",
            chat_id: chat_id,
            text: message_text,
            parse_mode: configuration.parse_mode || "Markdown",
            disable_notification: configuration.disable_notification || false,
            disable_web_page_preview: notification.metadata["disable_preview"] || false
          )
          
          build_result(response)
        end
      end
      
      def send_long_message(chat_id, message, notification)
        chunks = split_message(message)
        results = []
        
        chunks.each_with_index do |chunk, index|
          sleep(0.1) if index > 0 # Small delay between messages
          
          response = telegram_request(
            "sendMessage",
            chat_id: chat_id,
            text: chunk,
            parse_mode: configuration.parse_mode || "Markdown",
            disable_notification: true # Don't spam with notifications
          )
          
          results << response
          break unless response[:ok]
        end
        
        if results.all? { |r| r[:ok] }
          {
            status: :success,
            external_id: results.map { |r| r[:result]["message_id"] }.join(","),
            metadata: {
              message_ids: results.map { |r| r[:result]["message_id"] },
              chunks: chunks.length,
              delivered_at: Time.current
            }
          }
        else
          failed = results.find { |r| !r[:ok] }
          {
            status: :failure,
            error: failed[:description],
            metadata: { chunks_sent: results.count { |r| r[:ok] } }
          }
        end
      end
      
      def send_photo(chat_id, notification)
        photo_url = notification.metadata["photo"]
        caption = notification.message
        
        response = telegram_request(
          "sendPhoto",
          chat_id: chat_id,
          photo: photo_url,
          caption: truncate_caption(caption),
          parse_mode: configuration.parse_mode || "Markdown"
        )
        
        build_result(response)
      end
      
      def send_document(chat_id, notification)
        document_url = notification.metadata["document"]
        caption = notification.message
        
        response = telegram_request(
          "sendDocument",
          chat_id: chat_id,
          document: document_url,
          caption: truncate_caption(caption),
          parse_mode: configuration.parse_mode || "Markdown"
        )
        
        build_result(response)
      end
      
      def telegram_request(method, params)
        uri = URI("#{configuration.api_url}/bot#{configuration.bot_token}/#{method}")
        
        request = Net::HTTP::Post.new(uri)
        request["Content-Type"] = "application/json"
        request.body = params.to_json
        
        response = Net::HTTP.start(
          uri.hostname,
          uri.port,
          use_ssl: true,
          read_timeout: configuration.timeout || 30
        ) do |http|
          http.request(request)
        end
        
        parse_telegram_response(response)
      end
      
      def parse_telegram_response(response)
        body = JSON.parse(response.body)
        
        if body["ok"]
          {
            ok: true,
            result: body["result"]
          }
        else
          {
            ok: false,
            error_code: body["error_code"],
            description: body["description"]
          }
        end
      rescue JSON::ParserError
        {
          ok: false,
          description: "Invalid response from Telegram"
        }
      end
      
      def build_result(response)
        if response[:ok]
          {
            status: :success,
            external_id: response[:result]["message_id"].to_s,
            metadata: {
              message_id: response[:result]["message_id"],
              chat_id: response[:result]["chat"]["id"],
              date: Time.at(response[:result]["date"]),
              delivered_at: Time.current
            }
          }
        else
          handle_api_error(response)
        end
      end
      
      def handle_api_error(response)
        error_code = response[:error_code]
        description = response[:description]
        
        case error_code
        when 400
          handle_bad_request(description)
        when 401
          raise AuthenticationError, "Invalid bot token"
        when 403
          raise PermanentFailureError, "Bot blocked by user or chat not found"
        when 429
          handle_rate_limit(description)
        when 500, 502, 503
          raise TemporaryFailureError.new(
            "Telegram server error: #{description}",
            retry_after: 30
          )
        else
          {
            status: :failure,
            error: description,
            metadata: { error_code: error_code }
          }
        end
      end
      
      def handle_bad_request(description)
        case description
        when /chat not found/i
          raise ValidationError, "Chat not found"
        when /message text is empty/i
          raise ValidationError, "Message cannot be empty"
        when /message is too long/i
          raise ValidationError, "Message exceeds maximum length"
        when /wrong file identifier/i
          raise ValidationError, "Invalid file URL or identifier"
        else
          raise PermanentFailureError, "Bad request: #{description}"
        end
      end
      
      def handle_rate_limit(description)
        # Extract retry_after from description if present
        retry_after = if description.match(/retry after (\d+)/)
                       description.match(/retry after (\d+)/)[1].to_i
                     else
                       60
                     end
        
        raise RateLimitError.new(
          "Telegram rate limit exceeded: #{description}",
          retry_after: retry_after
        )
      end
      
      def handle_telegram_error(error)
        case error
        when Net::ReadTimeout, Net::OpenTimeout
          raise TemporaryFailureError.new("Request timeout", retry_after: 10)
        when Errno::ECONNREFUSED
          raise TemporaryFailureError.new("Connection refused", retry_after: 30)
        else
          raise PermanentFailureError, "Telegram delivery failed: #{error.message}"
        end
      end
      
      def split_message(message)
        # Smart split that tries to break at newlines or spaces
        chunks = []
        current_chunk = ""
        
        message.lines.each do |line|
          if (current_chunk + line).length > MAX_MESSAGE_LENGTH
            chunks << current_chunk.strip unless current_chunk.empty?
            current_chunk = line
          else
            current_chunk += line
          end
        end
        
        chunks << current_chunk.strip unless current_chunk.empty?
        chunks
      end
      
      def truncate_caption(caption)
        # Captions have a 1024 character limit
        return nil if caption.nil?
        
        if caption.length > 1024
          caption[0..1020] + "..."
        else
          caption
        end
      end
      
      def rate_limit_error
        {
          status: :failure,
          error: "Rate limit exceeded",
          metadata: {
            retry_after: 1,
            rate_limit: rate_limit_threshold
          }
        }
      end
      
      def format_message(notification)
        message = super(notification)
        
        # Escape special characters if using Markdown
        if configuration.parse_mode == "Markdown" && !notification.template.present?
          escape_markdown(message)
        else
          message
        end
      end
      
      def escape_markdown(text)
        # Escape special Markdown characters
        text.gsub(/([*_`\[\]])/, '\\\\\1')
      end
    end
  end
end