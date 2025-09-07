# frozen_string_literal: true

require "erb"
require "action_view"
require "ostruct"

module SolidNotify
  class TemplateResolver
    include ActionView::Helpers::OutputSafetyHelper
    include ActionView::Helpers::TagHelper
    include ActionView::Helpers::TextHelper
    include ActionView::Helpers::UrlHelper
    
    attr_reader :cache_store, :template_paths
    
    def initialize(cache_store: nil, template_paths: nil)
      @cache_store = cache_store || default_cache_store
      @template_paths = template_paths || SolidNotify.configuration.template_paths
      @template_cache = {}
    end
    
    def resolve(channel, template_name, data = {}, options = {})
      return nil unless template_name.present?
      
      cache_key = template_cache_key(channel, template_name, options)
      
      if !options[:skip_cache]
        cached = fetch_from_cache(cache_key)
        return render_cached_template(cached, data) if cached
      end
      
      template_path = find_template(channel, template_name, options[:format])
      return nil unless template_path
      
      template_content = load_template(template_path)
      compiled_template = compile_template(template_content, template_path)
      
      store_in_cache(cache_key, compiled_template)
      
      render_compiled_template(compiled_template, data, template_path)
    rescue => e
      handle_template_error(e, channel, template_name)
    end
    
    def template_exists?(channel, template_name, format = nil)
      find_template(channel, template_name, format).present?
    end
    
    def clear_cache!
      @template_cache.clear
      cache_store.delete_matched("solid_notify:templates:*") if cache_store
    end
    
    def precompile_templates
      channels = %w[email sms telegram whatsapp]
      compiled_count = 0
      
      channels.each do |channel|
        template_paths.each do |base_path|
          pattern = Rails.root.join(base_path, channel, "*.{erb,html.erb,text.erb}")
          Dir.glob(pattern).each do |path|
            template_name = File.basename(path).sub(/\.(html\.)?erb$/, "")
            
            begin
              resolve(channel, template_name, {}, skip_cache: false)
              compiled_count += 1
            rescue => e
              SolidNotify::RailsCompat.logger.warn("Failed to precompile template: #{path} - #{e.message}")
            end
          end
        end
      end
      
      compiled_count
    end
    
    private
    
    def find_template(channel, template_name, format = nil)
      search_paths = build_search_paths(channel, template_name, format)
      
      search_paths.each do |path|
        return path if File.exist?(path)
      end
      
      nil
    end
    
    def build_search_paths(channel, template_name, format)
      paths = []
      extensions = format_extensions(format)
      
      template_paths.each do |base_path|
        base = Rails.root.join(base_path, channel.to_s)
        
        # Try with locale if present
        if I18n.locale != I18n.default_locale
          locale_dir = base.join(I18n.locale.to_s)
          extensions.each do |ext|
            paths << locale_dir.join("#{template_name}#{ext}")
          end
        end
        
        # Try without locale
        extensions.each do |ext|
          paths << base.join("#{template_name}#{ext}")
        end
      end
      
      paths
    end
    
    def format_extensions(format)
      case format&.to_s
      when "html"
        [".html.erb", ".erb", ".html"]
      when "text"
        [".text.erb", ".txt.erb", ".erb", ".txt"]
      when "markdown"
        [".md.erb", ".markdown.erb", ".md"]
      else
        [".html.erb", ".text.erb", ".erb"]
      end
    end
    
    def load_template(path)
      File.read(path)
    end
    
    def compile_template(content, path)
      # Preprocess for security
      content = sanitize_template(content) if should_sanitize?(path)
      
      # Use safe_level: nil, trim_mode: "-" for security and formatting
      erb = ERB.new(content, trim_mode: "-")
      {
        erb: erb,
        source: content,
        compiled_at: Time.current,
        path: path.to_s
      }
    end
    
    def render_compiled_template(compiled, data, path)
      context = build_template_context(data, path)
      
      result = context.instance_eval do
        compiled[:erb].result(binding)
      end
      
      post_process_result(result, path)
    end
    
    def render_cached_template(cached, data)
      erb = ERB.new(cached[:source], trim_mode: "-")
      context = build_template_context(data, cached[:path])
      
      result = context.instance_eval { erb.result(binding) }
      post_process_result(result, cached[:path])
    end
    
    def build_template_context(data, path)
      TemplateContext.new(data, path, self)
    end
    
    def post_process_result(result, path)
      # Auto-escape HTML for email templates
      path_str = path.to_s
      if path_str.include?("email") && path_str.include?(".html")
        result = ensure_html_safety(result)
      end
      
      result
    end
    
    def ensure_html_safety(content)
      # Wrap in basic HTML structure if needed
      unless content.include?("<html") || content.include?("<!DOCTYPE")
        content = wrap_in_html_document(content)
      end
      
      # Add CSP meta tag for security
      content = add_content_security_policy(content)
      
      content
    end
    
    def wrap_in_html_document(content)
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
    
    def add_content_security_policy(html)
      return html unless html.include?("<head")
      
      csp_tag = '<meta http-equiv="Content-Security-Policy" content="default-src \'self\'; style-src \'self\' \'unsafe-inline\'; img-src \'self\' https: data:;">'
      
      html.sub(/<head[^>]*>/, "\\0\n    #{csp_tag}")
    end
    
    def sanitize_template(content)
      # Basic XSS prevention for user-provided data
      content.gsub(/<script\b[^<]*(?:(?!<\/script>)<[^<]*)*<\/script>/mi, "")
             .gsub(/javascript:/i, "")
             .gsub(/on\w+\s*=/i, "data-disabled-")
    end
    
    def should_sanitize?(path)
      # Sanitize HTML email templates
      path.to_s.include?("email") && path.to_s.include?(".html")
    end
    
    def template_cache_key(channel, template_name, options = {})
      parts = ["solid_notify", "templates", channel, template_name]
      parts << options[:format] if options[:format]
      parts << I18n.locale if I18n.locale != I18n.default_locale
      parts.join(":")
    end
    
    def fetch_from_cache(key)
      # Try memory cache first
      return @template_cache[key] if @template_cache[key]
      
      # Try persistent cache
      if cache_store
        cached = cache_store.fetch(key)
        @template_cache[key] = cached if cached
        cached
      end
    end
    
    def store_in_cache(key, compiled)
      @template_cache[key] = compiled
      
      if cache_store && caching_enabled?
        cache_store.write(key, compiled, expires_in: cache_ttl)
      end
    end
    
    def caching_enabled?
      SolidNotify::RailsCompat.production? || SolidNotify::RailsCompat.staging?
    end
    
    def cache_ttl
      1.hour
    end
    
    def default_cache_store
      SolidNotify::RailsCompat.cache
    end
    
    def handle_template_error(error, channel, template_name)
      SolidNotify::RailsCompat.logger.error(
        "Template rendering failed for #{channel}/#{template_name}: " \
        "#{error.class} - #{error.message}"
      )
      
      if SolidNotify::RailsCompat.development?
        raise TemplateError, "Failed to render template: #{error.message}"
      else
        nil # Fallback to plain message in production
      end
    end
    
    class TemplateContext
      include ERB::Util
      include ActionView::Helpers::TextHelper
      include ActionView::Helpers::UrlHelper
      include ActionView::Helpers::NumberHelper
      include ActionView::Helpers::DateHelper
      
      attr_reader :data, :template_path, :resolver
      
      def initialize(data, template_path, resolver)
        @data = data.is_a?(Hash) ? OpenStruct.new(data) : data
        @template_path = template_path
        @resolver = resolver
        @_original_data = data.is_a?(Hash) ? data : {}
        
        # Make data available as instance variables
        if data.is_a?(Hash)
          data.each do |key, value|
            instance_variable_set("@#{key}", auto_escape_if_needed(value)) if key.to_s.match?(/\A[a-z_]\w*\z/i)
          end
        end
      end
      
      def method_missing(method, *args, &block)
        if @data.respond_to?(method)
          @data.send(method, *args, &block)
        else
          super
        end
      end
      
      def respond_to_missing?(method, include_private = false)
        @data.respond_to?(method) || super
      end
      
      # Helper methods available in templates
      
      def render(partial_name, locals = {})
        channel = extract_channel_from_path
        partial_path = "_#{partial_name}"
        
        resolver.resolve(channel, partial_path, @data.to_h.merge(locals))
      end
      
      def t(key, options = {})
        I18n.t(key, **options)
      end
      
      def l(object, options = {})
        I18n.l(object, **options)
      end
      
      def format_currency(amount, currency = "USD")
        number_to_currency(amount, unit: currency_symbol(currency))
      end
      
      def format_date(date, format = :long)
        return "" unless date
        I18n.l(date.to_date, format: format)
      end
      
      def format_time(time, format = :long)
        return "" unless time
        I18n.l(time.to_time, format: format)
      end
      
      private
      
      def auto_escape_if_needed(value)
        # Auto-escape strings that might contain HTML for email templates
        if should_auto_escape? && value.is_a?(String)
          html_escape(value)
        else
          value
        end
      end
      
      def should_auto_escape?
        @template_path.to_s.include?("email") && @template_path.to_s.include?(".html")
      end
      
      def extract_channel_from_path
        @template_path.to_s.match(/\/([^\/]+)\/[^\/]+$/)[1] rescue "email"
      end
      
      def currency_symbol(currency)
        {
          "USD" => "$",
          "EUR" => "€",
          "GBP" => "£",
          "JPY" => "¥"
        }[currency] || currency
      end
    end
  end
end