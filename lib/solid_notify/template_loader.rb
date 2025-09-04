# frozen_string_literal: true

module SolidNotify
  class TemplateLoader
    attr_reader :channel, :resolver
    
    def initialize(channel, resolver: nil)
      @channel = channel.to_s
      @resolver = resolver || TemplateResolver.new
    end
    
    def load(template_name, data = {}, options = {})
      format = options[:format] || default_format
      
      result = resolver.resolve(channel, template_name, data, format: format)
      
      if result.nil? && options[:fallback]
        result = load_fallback(template_name, data, options)
      end
      
      process_result(result, options)
    end
    
    def exists?(template_name, format = nil)
      resolver.template_exists?(channel, template_name, format || default_format)
    end
    
    def preload(*template_names)
      template_names.flatten.each do |name|
        resolver.resolve(channel, name, {}, skip_cache: false)
      end
    end
    
    protected
    
    def default_format
      "text"
    end
    
    def load_fallback(template_name, data, options)
      # Try to load a generic fallback template
      resolver.resolve("generic", template_name, data, options) ||
        generate_default_content(template_name, data)
    end
    
    def generate_default_content(template_name, data)
      # Override in subclasses
      nil
    end
    
    def process_result(result, options)
      # Override in subclasses for channel-specific processing
      result
    end
  end
  
  class EmailTemplateLoader < TemplateLoader
    def initialize(resolver: nil)
      super("email", resolver: resolver)
    end
    
    protected
    
    def default_format
      "html"
    end
    
    def process_result(result, options)
      return result unless result && options[:inline_css]
      
      inline_css(result)
    end
    
    def inline_css(html)
      # Use premailer or similar to inline CSS
      # For now, just return the HTML as-is
      html
    end
    
    def generate_default_content(template_name, data)
      case template_name
      when "welcome"
        <<~HTML
          <h1>Welcome!</h1>
          <p>Thank you for joining us.</p>
        HTML
      when "notification"
        <<~HTML
          <div>
            <p>#{data[:message] || "You have a new notification"}</p>
          </div>
        HTML
      else
        nil
      end
    end
  end
  
  class SmsTemplateLoader < TemplateLoader
    MAX_LENGTH = 160
    
    def initialize(resolver: nil)
      super("sms", resolver: resolver)
    end
    
    protected
    
    def process_result(result, options)
      return result unless result
      
      # Truncate if needed
      if options[:truncate] && result.length > MAX_LENGTH
        result = truncate_message(result, MAX_LENGTH)
      end
      
      # Remove any HTML tags that might have leaked through
      strip_html(result)
    end
    
    def truncate_message(message, max_length)
      return message if message.length <= max_length
      
      truncated = message[0...(max_length - 3)]
      "#{truncated}..."
    end
    
    def strip_html(text)
      text.gsub(/<[^>]+>/, "")
          .gsub(/&nbsp;/, " ")
          .gsub(/&amp;/, "&")
          .gsub(/&lt;/, "<")
          .gsub(/&gt;/, ">")
          .strip
    end
    
    def generate_default_content(template_name, data)
      case template_name
      when "verification"
        "Your verification code is: #{data[:code]}"
      when "reminder"
        "Reminder: #{data[:message] || 'You have an upcoming event'}"
      else
        nil
      end
    end
  end
  
  class TelegramTemplateLoader < TemplateLoader
    def initialize(resolver: nil)
      super("telegram", resolver: resolver)
    end
    
    protected
    
    def default_format
      "markdown"
    end
    
    def process_result(result, options)
      return result unless result
      
      if options[:parse_mode] == "HTML"
        convert_markdown_to_html(result)
      elsif options[:parse_mode] != "Markdown"
        escape_markdown(result)
      else
        result
      end
    end
    
    def escape_markdown(text)
      text.gsub(/([*_`\[\]])/, '\\\\\1')
    end
    
    def convert_markdown_to_html(markdown)
      # Basic markdown to HTML conversion
      markdown
        .gsub(/\*\*(.*?)\*\*/, '<b>\1</b>')
        .gsub(/\*(.*?)\*/, '<i>\1</i>')
        .gsub(/`(.*?)`/, '<code>\1</code>')
        .gsub(/\[([^\]]+)\]\(([^)]+)\)/, '<a href="\2">\1</a>')
    end
    
    def generate_default_content(template_name, data)
      case template_name
      when "alert"
        "🚨 *Alert*\n\n#{data[:message] || 'Important notification'}"
      when "update"
        "📢 *Update*\n\n#{data[:message] || 'New information available'}"
      else
        nil
      end
    end
  end
  
  class WhatsappTemplateLoader < TemplateLoader
    def initialize(resolver: nil)
      super("whatsapp", resolver: resolver)
    end
    
    protected
    
    def process_result(result, options)
      return result unless result
      
      if options[:template_type] == "approved"
        format_approved_template(result, options[:parameters])
      else
        strip_unsupported_formatting(result)
      end
    end
    
    def format_approved_template(template, parameters)
      return template unless parameters
      
      # Replace parameter placeholders
      parameters.each_with_index do |param, index|
        template = template.gsub("{{#{index + 1}}}", param.to_s)
      end
      
      template
    end
    
    def strip_unsupported_formatting(text)
      # WhatsApp supports basic formatting
      text.gsub(/<[^>]+>/, "")
          .gsub(/\*\*(.*?)\*\*/, '*\1*')  # Bold
          .gsub(/__(.*?)__/, '_\1_')      # Italic
          .gsub(/~~(.*?)~~/, '~\1~')      # Strikethrough
          .strip
    end
    
    def generate_default_content(template_name, data)
      case template_name
      when "order_confirmation"
        "Your order has been confirmed!\nOrder ID: #{data[:order_id]}"
      when "appointment_reminder"
        "Reminder: You have an appointment on #{data[:date]} at #{data[:time]}"
      else
        nil
      end
    end
  end
end