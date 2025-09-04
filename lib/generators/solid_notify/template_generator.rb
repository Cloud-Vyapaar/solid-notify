# frozen_string_literal: true

require "rails/generators/base"

module SolidNotify
  module Generators
    class TemplateGenerator < Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)
      
      argument :channel, type: :string, desc: "Notification channel (email, sms, telegram, whatsapp)"
      argument :template_name, type: :string, desc: "Template name"
      
      class_option :format, type: :string, default: nil,
                   desc: "Template format (html, text, markdown)"
      class_option :locale, type: :string, default: nil,
                   desc: "Locale for the template (e.g., en, es, fr)"
      
      def validate_channel
        valid_channels = %w[email sms telegram whatsapp]
        unless valid_channels.include?(channel.downcase)
          raise Thor::Error, "Invalid channel. Must be one of: #{valid_channels.join(', ')}"
        end
      end
      
      def create_template_file
        template_dir = "app/views/solid_notify/#{channel.downcase}"
        template_dir = "#{template_dir}/#{options[:locale]}" if options[:locale]
        
        empty_directory template_dir
        
        extension = determine_extension
        template_file = "#{template_dir}/#{template_name}#{extension}"
        
        template template_for_channel, template_file
        
        # Create a text version for HTML emails
        if channel.downcase == "email" && extension == ".html.erb"
          text_file = "#{template_dir}/#{template_name}.text.erb"
          template "email_text.erb", text_file
        end
      end
      
      def create_preview_file
        return unless channel.downcase == "email"
        
        preview_dir = "test/mailers/previews"
        empty_directory preview_dir
        
        preview_file = "#{preview_dir}/solid_notify_#{template_name}_preview.rb"
        template "preview.rb.erb", preview_file
      end
      
      def display_usage_instructions
        say "\nTemplate created successfully!", :green
        say "\nUsage example:"
        say "  SolidNotify.notify("
        say "    recipient: '#{example_recipient}',"
        say "    via: :#{channel.downcase},"
        say "    template: '#{template_name}',"
        say "    template_data: {"
        say "      # Add your template variables here"
        say "    }"
        say "  )"
        
        if channel.downcase == "email"
          say "\nPreview your email template:"
          say "  rails solid_notify:preview:#{template_name}"
        end
      end
      
      private
      
      def determine_extension
        format = options[:format] || default_format_for_channel
        
        case format
        when "html"
          ".html.erb"
        when "text"
          ".text.erb"
        when "markdown"
          ".md.erb"
        else
          ".erb"
        end
      end
      
      def default_format_for_channel
        case channel.downcase
        when "email"
          "html"
        when "telegram"
          "markdown"
        else
          "text"
        end
      end
      
      def template_for_channel
        "#{channel.downcase}.erb"
      end
      
      def example_recipient
        case channel.downcase
        when "email"
          "user@example.com"
        when "sms", "whatsapp"
          "+1234567890"
        when "telegram"
          "@username or chat_id"
        else
          "recipient"
        end
      end
      
      def template_variables
        {
          template_name: template_name,
          channel: channel.downcase,
          format: options[:format] || default_format_for_channel,
          locale: options[:locale]
        }
      end
    end
  end
end