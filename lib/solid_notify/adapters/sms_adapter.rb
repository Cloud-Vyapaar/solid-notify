# frozen_string_literal: true

require "net/http"
require "json"
require "timeout"
require "active_support/core_ext/object/blank"

module SolidNotify
  module Adapters
    class SmsAdapter < Base
      TWILIO_API_BASE = "https://api.twilio.com/2010-04-01"
      MAX_SMS_LENGTH = 1600
      SINGLE_SMS_LENGTH = 160
      
      def deliver(notification)
        validate_configuration!
        validate_recipient(notification.recipient)
        
        return rate_limit_error if rate_limited?(notification)
        
        phone_number = normalize_phone_number(notification.recipient)
        message_segments = segment_message(notification.message)
        
        instrument("sms.deliver", notification_id: notification.id) do
          if message_segments.length > 1
            deliver_multipart_sms(phone_number, message_segments, notification)
          else
            deliver_single_sms(phone_number, message_segments.first, notification)
          end
        end
      rescue Net::HTTPClientException => e
        handle_twilio_error(e)
      rescue Timeout::Error => e
        raise TemporaryFailureError.new("Request timeout", retry_after: 10)
      rescue Net::HTTPError => e
        raise PermanentFailureError, "HTTP error: #{e.message}"
      rescue StandardError => e
        # Only wrap non-SolidNotify errors
        unless e.is_a?(SolidNotify::Error)
          raise PermanentFailureError, "SMS delivery failed: #{e.message}"
        else
          raise e
        end
      end
      
      def validate_recipient(recipient)
        # E.164 format validation
        unless recipient.match?(/\A\+[1-9]\d{1,14}\z/)
          # Try to normalize if not in E.164 format
          normalized = normalize_phone_number(recipient)
          unless normalized.match?(/\A\+[1-9]\d{1,14}\z/)
            raise ValidationError, "Invalid phone number format. Must be E.164 format: #{recipient}"
          end
        end
      end
      
      def supports_templates?
        false # SMS typically doesn't support rich templates
      end
      
      def supports_attachments?
        false # Basic SMS doesn't support attachments (MMS would)
      end
      
      def max_message_length
        MAX_SMS_LENGTH
      end
      
      protected
      
      def adapter_config
        SolidNotify.configuration.adapters.sms
      end
      
      def rate_limit_enabled?
        true # Always enable rate limiting for SMS
      end
      
      def rate_limit_threshold
        @configuration.rate_limit || 1 # Default 1 SMS per second
      end
      
      def rate_limit_window
        1 # 1 second window for SMS rate limiting
      end
      
      private
      
      def validate_configuration!
        %i[account_sid auth_token from_number].each do |field|
          unless @configuration.send(field).present?
            raise ConfigurationError, "SMS #{field} not configured"
          end
        end
        
        unless @configuration.provider == :twilio
          raise ConfigurationError, "Currently only Twilio provider is supported"
        end
      end
      
      def normalize_phone_number(phone)
        # Return as-is if already in proper E.164 format
        return phone if phone.match?(/\A\+[1-9]\d{1,14}\z/)
        
        # Remove all non-digits
        digits = phone.gsub(/\D/, "")
        
        # Add country code if not present (assuming US)
        if digits.length == 10
          digits = "1#{digits}"
        end
        
        # Add + prefix
        "+#{digits}"
      end
      
      def segment_message(message)
        return [message] if message.length <= SINGLE_SMS_LENGTH
        
        # For multipart messages, each segment can be 153 chars (7 chars for headers)
        segment_length = 153
        segments = []
        
        message.chars.each_slice(segment_length) do |chars|
          segments << chars.join
        end
        
        # Add segment indicators
        total = segments.length
        segments.map.with_index do |segment, index|
          "(#{index + 1}/#{total}) #{segment}"
        end
      end
      
      def deliver_single_sms(to, message, notification)
        response = send_twilio_request(
          to: to,
          body: message,
          status_callback: @configuration.status_callback_url
        )
        
        if response[:success]
          {
            status: :success,
            external_id: response[:sid],
            metadata: {
              sid: response[:sid],
              segments: 1,
              status: response[:status],
              delivered_at: Time.current
            }
          }
        else
          {
            status: :failure,
            error: response[:error],
            metadata: { attempted_at: Time.current }
          }
        end
      end
      
      def deliver_multipart_sms(to, segments, notification)
        results = []
        
        segments.each_with_index do |segment, index|
          # Add small delay between segments to ensure order
          sleep(0.1) if index > 0
          
          response = send_twilio_request(
            to: to,
            body: segment,
            status_callback: @configuration.status_callback_url
          )
          
          results << response
          
          # Stop sending if one fails
          break unless response[:success]
        end
        
        if results.all? { |r| r[:success] }
          {
            status: :success,
            external_id: results.map { |r| r[:sid] }.join(","),
            metadata: {
              sids: results.map { |r| r[:sid] },
              segments: segments.length,
              delivered_at: Time.current
            }
          }
        else
          failed = results.find { |r| !r[:success] }
          {
            status: :failure,
            error: failed[:error],
            metadata: {
              segments_sent: results.count { |r| r[:success] },
              total_segments: segments.length
            }
          }
        end
      end
      
      def send_twilio_request(to:, body:, status_callback: nil)
        uri = URI("#{TWILIO_API_BASE}/Accounts/#{@configuration.account_sid}/Messages.json")
        
        params = {
          "To" => to,
          "From" => @configuration.from_number,
          "Body" => body
        }
        
        params["StatusCallback"] = status_callback if status_callback.present?
        
        request = Net::HTTP::Post.new(uri)
        request.basic_auth(@configuration.account_sid, @configuration.auth_token)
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
          handle_bad_request(body)
        when 401
          handle_auth_error(body)
        when 429
          handle_rate_limit(body)
        when 500, 502, 503
          handle_server_error(body)
        else
          raise PermanentFailureError, body["message"] || "Unknown Twilio error"
        end
      rescue JSON::ParserError
        raise PermanentFailureError, "Invalid response from Twilio"
      end
      
      def handle_bad_request(body)
        error_code = body["code"]
        
        case error_code
        when 21211 # Invalid phone number
          raise ValidationError, "Invalid phone number: #{body["message"]}"
        when 21408 # Number not verified in trial
          raise ConfigurationError, "Phone number not verified for trial account"
        else
          raise PermanentFailureError, "Bad request: #{body["message"]}"
        end
      end
      
      def handle_auth_error(body)
        raise AuthenticationError, "Twilio authentication failed: #{body["message"]}"
      end
      
      def handle_rate_limit(body)
        retry_after = extract_retry_after(body)
        raise RateLimitError.new(
          "Twilio rate limit exceeded: #{body["message"]}",
          retry_after: retry_after
        )
      end
      
      def handle_server_error(body)
        raise TemporaryFailureError.new(
          "Twilio server error: #{body["message"]}",
          retry_after: 30
        )
      end
      
      def handle_twilio_error(error)
        case error.message
        when /timeout/i
          raise TemporaryFailureError.new("Request timeout", retry_after: 10)
        when /connection refused/i
          raise TemporaryFailureError.new("Connection refused", retry_after: 30)
        else
          raise PermanentFailureError, "SMS delivery failed: #{error.message}"
        end
      end
      
      def handle_permanent_error(error)
        raise PermanentFailureError, "SMS delivery failed: #{error.message}"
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
      
      def extract_retry_after(body)
        # Twilio typically returns retry-after in headers, 
        # but we'll default to 60 seconds if not provided
        60
      end
    end
  end
end