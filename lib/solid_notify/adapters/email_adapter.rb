# frozen_string_literal: true

require "action_mailer"
require "mail"
require "securerandom"
require "pathname"

module SolidNotify
  module Adapters
    class EmailAdapter < Base
      def deliver(notification)
        validate_configuration!
        validate_recipient(notification.recipient)
        
        return rate_limit_error if rate_limited?(notification)
        
        instrument("email.deliver", notification_id: notification.id) do
          mailer = build_mailer(notification)
          mail_message = mailer.deliver_now
          
          if mail_message
            {
              status: :success,
              external_id: mail_message.message_id,
              metadata: {
                message_id: mail_message.message_id,
                delivered_at: Time.current,
                subject: extract_subject(notification),
                attachments_count: extract_attachments(notification).size
              }
            }
          else
            {
              status: :failure,
              error: "Failed to deliver email",
              metadata: { attempted_at: Time.current }
            }
          end
        end
      rescue Net::SMTPAuthenticationError => e
        handle_auth_error(e)
      rescue Net::SMTPServerBusy => e
        handle_temporary_error(e)
      rescue ValidationError => e
        raise e  # Re-raise validation errors as-is
      rescue => e
        handle_permanent_error(e)
      end
      
      def validate_recipient(recipient)
        unless recipient.match?(/\A[\w+\-.]+@[a-z\d\-]+(\.[a-z\d\-]+)*\.[a-z]+\z/i)
          raise ValidationError, "Invalid email address: #{recipient}"
        end
      end
      
      def supports_templates?
        true
      end
      
      def supports_attachments?
        true
      end
      
      def max_message_length
        nil # No practical limit for emails
      end
      
      protected
      
      def adapter_config
        SolidNotify.configuration.adapters.email
      end
      
      def rate_limit_enabled?
        false # Email adapter doesn't use rate limiting by default
      end
      
      def rate_limit_threshold
        100
      end
      
      private
      
      def validate_configuration!
        unless configuration.from_address.present?
          raise ConfigurationError, "Email from_address not configured"
        end
        
        if configuration.delivery_method == :smtp && configuration.smtp_settings.blank?
          raise ConfigurationError, "SMTP settings not configured"
        end
      end
      
      def build_mailer(notification)
        NotificationMailer.new(notification, configuration)
      end
      
      def extract_subject(notification)
        notification.metadata["subject"] || 
          notification.template || 
          "Notification"
      end
      
      def extract_attachments(notification)
        notification.metadata["attachments"] || []
      end
      
      def rate_limit_error
        {
          status: :failure,
          error: "Rate limit exceeded",
          metadata: {
            retry_after: 60,
            rate_limit: rate_limit_threshold
          }
        }
      end
      
      def handle_auth_error(error)
        raise AuthenticationError, "SMTP authentication failed: #{error.message}"
      end
      
      def handle_temporary_error(error)
        raise TemporaryFailureError.new(
          "Temporary email delivery failure: #{error.message}",
          retry_after: 30
        )
      end
      
      def handle_permanent_error(error)
        raise PermanentFailureError, "Email delivery failed: #{error.message}"
      end
      
      # Internal mailer class that uses ActionMailer
      class NotificationMailer < ActionMailer::Base
        def initialize(notification, config)
          @notification = notification
          @config = config
          configure_delivery
          super()
        end
        
        def deliver_now
          @mail_message = mail(
            to: @notification.recipient,
            from: @config.from_address,
            reply_to: @config.reply_to,
            subject: extract_subject
          ) do |format|
            if html_template?
              format.html { build_html_body }
              format.text { build_text_body }
            else
              format.text { build_text_body }
            end
          end
          
          @mail_message.deliver_now
          @mail_message
        end
        
        def message_id
          @mail_message&.message_id || "msg-#{SecureRandom.hex(8)}"
        end
        
        private
        
        def configure_delivery
          ActionMailer::Base.delivery_method = @config.delivery_method
          
          if @config.delivery_method == :smtp
            ActionMailer::Base.smtp_settings = @config.smtp_settings.to_h
          end
          
          ActionMailer::Base.default_options = {
            from: @config.from_address,
            reply_to: @config.reply_to
          }.compact
        end
        
        def extract_subject
          @notification.metadata["subject"] || 
            @notification.template&.humanize || 
            "Notification"
        end
        
        def build_body
          if @notification.template.present?
            render_template
          else
            @notification.message
          end
        end
        
        def build_html_body
          content = build_body
          if content.include?("<html") || content.include?("<body")
            content
          else
            wrap_in_html(content)
          end
        end
        
        def build_text_body
          content = build_body
          if html_template?
            strip_html(content)
          else
            content
          end
        end
        
        def html_template?
          @notification.template.present? && 
            (template_path.to_s.include?(".html") || 
             @notification.template_data&.dig("format") == "html")
        end
        
        def template_path
          @template_path ||= find_template
        end
        
        def find_template
          root = SolidNotify::RailsCompat.root
          
          SolidNotify.configuration.template_paths.each do |base_path|
            %w[.html.erb .erb .html .text].each do |ext|
              path = root.join(base_path, "email", "#{@notification.template}#{ext}")
              return path if File.exist?(path)
            end
          end
          nil
        end
        
        def render_template
          return @notification.message unless template_path
          
          template_content = File.read(template_path)
          erb = ERB.new(template_content)
          
          context = OpenStruct.new(@notification.template_data || {})
          context.instance_eval { erb.result(binding) }
        rescue => e
          SolidNotify::RailsCompat.logger.error "Email template rendering failed: #{e.message}"
          @notification.message
        end
        
        def wrap_in_html(content)
          <<~HTML
            <!DOCTYPE html>
            <html>
              <head>
                <meta charset="UTF-8">
                <meta name="viewport" content="width=device-width, initial-scale=1.0">
              </head>
              <body>
                #{content}
              </body>
            </html>
          HTML
        end
        
        def strip_html(html)
          html.gsub(/<[^>]+>/, "")
              .gsub(/&nbsp;/, " ")
              .gsub(/&amp;/, "&")
              .gsub(/&lt;/, "<")
              .gsub(/&gt;/, ">")
              .gsub(/&quot;/, '"')
              .gsub(/&#39;/, "'")
              .strip
        end
      end
    end
  end
end