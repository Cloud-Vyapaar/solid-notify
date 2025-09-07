# frozen_string_literal: true

module SolidNotify
  module Adapters
    class Base
      attr_reader :configuration

      def initialize
        @configuration = adapter_config
      end

      def deliver(notification)
        raise NotImplementedError, "#{self.class.name} must implement #deliver"
      end

      def validate_recipient(recipient)
        raise NotImplementedError, "#{self.class.name} must implement #validate_recipient"
      end

      def format_message(notification)
        if notification.template.present?
          render_template(notification)
        else
          notification.message
        end
      end

      def supports_templates?
        false
      end

      def supports_attachments?
        false
      end

      def max_message_length
        nil
      end

      protected

      def instrument(event_name, payload = {})
        ActiveSupport::Notifications.instrument(
          "#{event_name}.solid_notify",
          payload
        ) do
          yield if block_given?
        end
      end

      def log_delivery(notification, success: true, error: nil, metadata: {})
        SolidNotify::RailsCompat.logger.tagged("SolidNotify", self.class.name) do
          if success
            SolidNotify::RailsCompat.logger.info({
              event: "notification_delivered",
              notification_id: notification.id,
              channel: notification.channel,
              recipient: mask_recipient(notification.recipient),
              metadata: metadata
            }.to_json)
          else
            SolidNotify::RailsCompat.logger.error({
              event: "notification_failed",
              notification_id: notification.id,
              channel: notification.channel,
              recipient: mask_recipient(notification.recipient),
              error: error,
              metadata: metadata
            }.to_json)
          end
        end
      end

      def render_template(notification)
        template_path = find_template(notification)
        return notification.message unless template_path

        template_content = File.read(template_path)
        erb = ERB.new(template_content)
        
        context = OpenStruct.new(notification.template_data || {})
        context.instance_eval { erb.result(binding) }
      rescue => e
        SolidNotify::RailsCompat.logger.error "Template rendering failed: #{e.message}"
        notification.message
      end

      def find_template(notification)
        SolidNotify.configuration.template_paths.each do |base_path|
          path = SolidNotify::RailsCompat.root.join(base_path, notification.channel, "#{notification.template}.erb")
          return path if File.exist?(path)
          
          path = SolidNotify::RailsCompat.root.join(base_path, notification.channel, "#{notification.template}.html.erb")
          return path if File.exist?(path)
        end
        nil
      end

      def mask_recipient(recipient)
        case recipient
        when /\A[\w+\-.]+@[a-z\d\-]+(\.[a-z\d\-]+)*\.[a-z]+\z/i # Email
          parts = recipient.split("@")
          name = parts[0]
          domain = parts[1]
          masked_name = name[0..1] + "*" * (name.length - 2)
          "#{masked_name}@#{domain}"
        when /\A\+?[1-9]\d{1,14}\z/ # Phone number
          recipient[0..3] + "*" * (recipient.length - 7) + recipient[-3..]
        else
          recipient[0..2] + "*" * [recipient.length - 3, 5].min
        end
      end

      def rate_limited?(notification)
        return false unless rate_limit_enabled?

        key = rate_limit_key(notification)
        current_count = rate_limit_store.increment(key, 1, expires_in: rate_limit_window)
        
        current_count > rate_limit_threshold
      end

      def rate_limit_enabled?
        false
      end

      def rate_limit_key(notification)
        "solid_notify:rate_limit:#{notification.channel}:#{notification.recipient}"
      end

      def rate_limit_window
        3600 # 1 hour in seconds
      end

      def rate_limit_threshold
        100
      end

      def rate_limit_store
        @rate_limit_store ||= ActiveSupport::Cache::MemoryStore.new
      end

      def adapter_config
        raise NotImplementedError, "#{self.class.name} must implement #adapter_config"
      end

      def handle_delivery_result(notification, result)
        if result[:success]
          notification.mark_as_delivered!(
            external_id: result[:external_id],
            metadata: result[:metadata] || {}
          )
          log_delivery(notification, success: true, metadata: result[:metadata])
        else
          notification.mark_as_failed!(
            error_message: result[:error],
            metadata: result[:metadata] || {}
          )
          log_delivery(notification, success: false, error: result[:error], metadata: result[:metadata])
        end
        result
      end
    end
  end
end