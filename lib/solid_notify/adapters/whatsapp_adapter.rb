# frozen_string_literal: true

require "net/http"
require "json"

module SolidNotify
  module Adapters
    class WhatsappAdapter < Base
      TWILIO_API_BASE = "https://api.twilio.com/2010-04-01"
      MAX_MESSAGE_LENGTH = 4096
      SESSION_TIMEOUT = 24.hours
      
      def deliver(notification)
        validate_configuration!
        validate_recipient(notification.recipient)
        
        return rate_limit_error if rate_limited?(notification)
        
        phone_number = normalize_phone_number(notification.recipient)
        
        instrument("whatsapp.deliver", notification_id: notification.id) do
          if notification.template.present?
            send_template_message(phone_number, notification)
          elsif notification.metadata["media_url"].present?
            send_media_message(phone_number, notification)
          else
            send_text_message(phone_number, notification)
          end
        end
      rescue => e
        handle_whatsapp_error(e)
      end
      
      def validate_recipient(recipient)
        # WhatsApp uses E.164 format
        unless recipient.match?(/\A\+[1-9]\d{1,14}\z/)
          normalized = normalize_phone_number(recipient)
          unless normalized.match?(/\A\+[1-9]\d{1,14}\z/)
            raise ValidationError, "Invalid WhatsApp number format. Must be E.164 format: #{recipient}"
          end
        end
      end
      
      def supports_templates?
        true # WhatsApp Business API supports templates
      end
      
      def supports_attachments?
        true # Supports images, documents, audio, video
      end
      
      def max_message_length
        MAX_MESSAGE_LENGTH
      end
      
      protected
      
      def adapter_config
        SolidNotify.configuration.adapters.whatsapp
      end
      
      def rate_limit_enabled?
        true
      end
      
      def rate_limit_threshold
        configuration.rate_limit || 10 # Default 10 messages per second
      end
      
      def rate_limit_window
        1 # 1 second
      end
      
      private
      
      def validate_configuration!
        if configuration.provider == :twilio
          validate_twilio_config!
        else
          validate_generic_config!
        end
      end
      
      def validate_twilio_config!
        %i[account_sid auth_token from_number].each do |field|
          value = if field == :from_number
                   configuration.from_number
                 else
                   # Try to get from SMS config as they're often shared
                   configuration.send(field) || 
                     SolidNotify.configuration.adapters.sms&.send(field)
                 end
          
          unless value.present?
            raise ConfigurationError, "WhatsApp #{field} not configured"
          end
        end
      end
      
      def validate_generic_config!
        %i[api_key api_url from_number].each do |field|
          unless configuration.send(field).present?
            raise ConfigurationError, "WhatsApp #{field} not configured"
          end
        end
      end
      
      def normalize_phone_number(phone)
        # Remove all non-digits
        digits = phone.gsub(/\D/, "")
        
        # Add country code if not present (assuming US)
        if digits.length == 10
          digits = "1#{digits}"
        end
        
        # Ensure WhatsApp format (with whatsapp: prefix for Twilio)
        formatted = digits.start_with?("+") ? digits : "+#{digits}"
        
        if configuration.provider == :twilio
          "whatsapp:#{formatted}"
        else
          formatted
        end
      end
      
      def send_text_message(to, notification)
        if configuration.provider == :twilio
          send_twilio_message(to, notification.message, notification)
        else
          send_generic_message(to, notification.message, notification)
        end
      end
      
      def send_template_message(to, notification)
        template_name = notification.template
        template_params = notification.template_data || {}
        
        if configuration.provider == :twilio
          # Twilio uses content templates
          body = format_template_message(template_name, template_params)
          send_twilio_message(to, body, notification)
        else
          # Generic WhatsApp Business API template
          send_generic_template(to, template_name, template_params, notification)
        end
      end
      
      def send_media_message(to, notification)
        media_url = notification.metadata["media_url"]
        caption = notification.message
        
        if configuration.provider == :twilio
          send_twilio_media(to, media_url, caption, notification)
        else
          send_generic_media(to, media_url, caption, notification)
        end
      end
      
      def send_twilio_message(to, body, notification)
        response = twilio_request(
          To: to,
          From: "whatsapp:#{configuration.from_number}",
          Body: body,
          StatusCallback: configuration.webhook_url
        )
        
        build_twilio_result(response)
      end
      
      def send_twilio_media(to, media_url, caption, notification)
        params = {
          To: to,
          From: "whatsapp:#{configuration.from_number}",
          MediaUrl: media_url
        }
        
        params[:Body] = caption if caption.present?
        params[:StatusCallback] = configuration.webhook_url if configuration.webhook_url
        
        response = twilio_request(params)
        build_twilio_result(response)
      end
      
      def twilio_request(params)
        account_sid = configuration.account_sid || 
                     SolidNotify.configuration.adapters.sms&.account_sid
        auth_token = configuration.auth_token || 
                    SolidNotify.configuration.adapters.sms&.auth_token
        
        uri = URI("#{TWILIO_API_BASE}/Accounts/#{account_sid}/Messages.json")
        
        request = Net::HTTP::Post.new(uri)
        request.basic_auth(account_sid, auth_token)
        request.set_form_data(params)
        
        response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: true) do |http|
          http.request(request)
        end
        
        parse_twilio_response(response)
      end
      
      def parse_twilio_response(response)
        body = JSON.parse(response.body)
        
        case response.code.to_i
        when 201
          {
            success: true,
            sid: body["sid"],
            status: body["status"]
          }
        when 400
          handle_twilio_bad_request(body)
        when 401
          raise AuthenticationError, "Twilio authentication failed: #{body["message"]}"
        when 429
          handle_twilio_rate_limit(body)
        when 500, 502, 503
          raise TemporaryFailureError.new(
            "Twilio server error: #{body["message"]}",
            retry_after: 30
          )
        else
          {
            success: false,
            error: body["message"] || "Unknown error"
          }
        end
      rescue JSON::ParserError
        {
          success: false,
          error: "Invalid response from Twilio"
        }
      end
      
      def send_generic_message(to, body, notification)
        payload = {
          messaging_product: "whatsapp",
          to: to.gsub(/[^\d+]/, ""), # Remove whatsapp: prefix if present
          type: "text",
          text: { body: body }
        }
        
        response = generic_api_request(payload)
        build_generic_result(response)
      end
      
      def send_generic_template(to, template_name, params, notification)
        payload = {
          messaging_product: "whatsapp",
          to: to.gsub(/[^\d+]/, ""),
          type: "template",
          template: {
            name: template_name,
            language: { code: params[:language] || "en" },
            components: build_template_components(params)
          }
        }
        
        response = generic_api_request(payload)
        build_generic_result(response)
      end
      
      def send_generic_media(to, media_url, caption, notification)
        media_type = detect_media_type(media_url)
        
        payload = {
          messaging_product: "whatsapp",
          to: to.gsub(/[^\d+]/, ""),
          type: media_type,
          media_type => {
            link: media_url
          }
        }
        
        payload[media_type][:caption] = caption if caption.present? && media_type == "image"
        
        response = generic_api_request(payload)
        build_generic_result(response)
      end
      
      def generic_api_request(payload)
        uri = URI("#{configuration.api_url}/messages")
        
        request = Net::HTTP::Post.new(uri)
        request["Authorization"] = "Bearer #{configuration.api_key}"
        request["Content-Type"] = "application/json"
        request.body = payload.to_json
        
        response = Net::HTTP.start(
          uri.hostname,
          uri.port,
          use_ssl: true,
          read_timeout: 30
        ) do |http|
          http.request(request)
        end
        
        parse_generic_response(response)
      end
      
      def parse_generic_response(response)
        body = JSON.parse(response.body)
        
        case response.code.to_i
        when 200, 201
          {
            success: true,
            id: body.dig("messages", 0, "id"),
            status: "sent"
          }
        when 400
          handle_generic_bad_request(body)
        when 401
          raise AuthenticationError, "WhatsApp API authentication failed"
        when 429
          handle_generic_rate_limit(body)
        when 500, 503
          raise TemporaryFailureError.new("WhatsApp server error", retry_after: 30)
        else
          {
            success: false,
            error: body.dig("error", "message") || "Unknown error"
          }
        end
      rescue JSON::ParserError
        {
          success: false,
          error: "Invalid response from WhatsApp API"
        }
      end
      
      def build_twilio_result(response)
        if response[:success]
          {
            status: :success,
            external_id: response[:sid],
            metadata: {
              sid: response[:sid],
              status: response[:status],
              provider: "twilio",
              delivered_at: Time.current
            }
          }
        else
          {
            status: :failure,
            error: response[:error],
            metadata: { provider: "twilio" }
          }
        end
      end
      
      def build_generic_result(response)
        if response[:success]
          {
            status: :success,
            external_id: response[:id],
            metadata: {
              message_id: response[:id],
              status: response[:status],
              delivered_at: Time.current
            }
          }
        else
          {
            status: :failure,
            error: response[:error]
          }
        end
      end
      
      def format_template_message(template_name, params)
        # Load template from configured paths
        template_content = load_template(template_name)
        return template_name unless template_content
        
        # Simple variable substitution
        params.each do |key, value|
          template_content.gsub!("{{#{key}}}", value.to_s)
        end
        
        template_content
      end
      
      def load_template(template_name)
        SolidNotify.configuration.template_paths.each do |base_path|
          path = Rails.root.join(base_path, "whatsapp", "#{template_name}.txt")
          return File.read(path) if File.exist?(path)
        end
        nil
      end
      
      def build_template_components(params)
        components = []
        
        if params[:header_params].present?
          components << {
            type: "header",
            parameters: params[:header_params].map { |p| { type: "text", text: p } }
          }
        end
        
        if params[:body_params].present?
          components << {
            type: "body",
            parameters: params[:body_params].map { |p| { type: "text", text: p } }
          }
        end
        
        components
      end
      
      def detect_media_type(url)
        case url.downcase
        when /\.(jpg|jpeg|png|gif)$/i
          "image"
        when /\.(pdf|doc|docx)$/i
          "document"
        when /\.(mp4|avi|mov)$/i
          "video"
        when /\.(mp3|wav|ogg)$/i
          "audio"
        else
          "document" # Default to document
        end
      end
      
      def handle_twilio_bad_request(body)
        case body["code"]
        when 21211
          raise ValidationError, "Invalid WhatsApp number"
        when 63007
          raise TemporaryFailureError.new(
            "User not in WhatsApp session window",
            retry_after: SESSION_TIMEOUT.to_i
          )
        else
          raise PermanentFailureError, "Bad request: #{body["message"]}"
        end
      end
      
      def handle_generic_bad_request(body)
        error_code = body.dig("error", "code")
        
        case error_code
        when 100
          raise ValidationError, "Invalid parameter: #{body.dig("error", "message")}"
        when 131030
          raise TemporaryFailureError.new(
            "User not in WhatsApp session window",
            retry_after: SESSION_TIMEOUT.to_i
          )
        else
          raise PermanentFailureError, body.dig("error", "message")
        end
      end
      
      def handle_twilio_rate_limit(body)
        raise RateLimitError.new(
          "WhatsApp rate limit exceeded",
          retry_after: 60
        )
      end
      
      def handle_generic_rate_limit(body)
        retry_after = body.dig("error", "details", "retry_after") || 60
        
        raise RateLimitError.new(
          "WhatsApp rate limit exceeded",
          retry_after: retry_after
        )
      end
      
      def handle_whatsapp_error(error)
        case error
        when Net::ReadTimeout, Net::OpenTimeout
          raise TemporaryFailureError.new("Request timeout", retry_after: 10)
        when Errno::ECONNREFUSED
          raise TemporaryFailureError.new("Connection refused", retry_after: 30)
        else
          raise PermanentFailureError, "WhatsApp delivery failed: #{error.message}"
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
    end
  end
end