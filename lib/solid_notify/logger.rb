# frozen_string_literal: true

require "logger"
require "json"

module SolidNotify
  class Logger
    LEVELS = {
      debug: ::Logger::DEBUG,
      info: ::Logger::INFO,
      warn: ::Logger::WARN,
      error: ::Logger::ERROR,
      fatal: ::Logger::FATAL
    }.freeze
    
    attr_reader :logger, :formatter, :context
    
    def initialize(logger: nil, formatter: nil)
      @logger = logger || default_logger
      @formatter = formatter || StructuredFormatter.new
      @context = {}
      
      configure_logger
    end
    
    LEVELS.keys.each do |level|
      define_method(level) do |message = nil, **metadata, &block|
        return unless @logger.send("#{level}?")
        
        log_structured(level, message, metadata, &block)
      end
    end
    
    def with_context(context_data)
      old_context = @context.dup
      @context.merge!(context_data)
      yield
    ensure
      @context = old_context
    end
    
    def tag(*tags)
      with_context(tags: tags) { yield }
    end
    
    def silence(temporary_level = :error)
      old_level = @logger.level
      @logger.level = LEVELS[temporary_level]
      yield
    ensure
      @logger.level = old_level
    end
    
    private
    
    def default_logger
      if defined?(Rails.logger)
        Rails.logger
      else
        ::Logger.new($stdout)
      end
    end
    
    def configure_logger
      @logger.formatter = @formatter if @logger.respond_to?(:formatter=)
    end
    
    def log_structured(level, message, metadata, &block)
      data = build_log_data(message, metadata, &block)
      
      if @formatter.is_a?(StructuredFormatter)
        @logger.send(level, data)
      else
        @logger.send(level) { format_message(data) }
      end
    end
    
    def build_log_data(message, metadata, &block)
      data = {
        timestamp: Time.current.iso8601,
        level: metadata[:level] || caller_locations(2, 1)[0].label,
        service: "solid_notify"
      }
      
      # Add context
      data.merge!(@context)
      
      # Add message
      if block_given?
        data[:message] = block.call
      elsif message.is_a?(Hash)
        data.merge!(message)
      else
        data[:message] = message
      end
      
      # Add metadata
      data.merge!(metadata) unless metadata.empty?
      
      # Add automatic fields
      add_automatic_fields(data)
      
      data
    end
    
    def add_automatic_fields(data)
      # Add request ID if available
      if defined?(RequestStore) && RequestStore.store[:request_id]
        data[:request_id] = RequestStore.store[:request_id]
      end
      
      # Add thread ID
      data[:thread_id] = Thread.current.object_id
      
      # Add process ID
      data[:pid] = Process.pid
      
      # Add hostname
      data[:hostname] = Socket.gethostname rescue nil
      
      # Add environment
      data[:environment] = Rails.env if defined?(Rails.env)
      
      data
    end
    
    def format_message(data)
      if data[:message]
        message_parts = ["[SolidNotify]", data[:message]]
        message_parts << data.except(:message, :timestamp, :level, :service).to_json if data.keys.length > 4
        message_parts.join(" ")
      else
        "[SolidNotify] #{data.to_json}"
      end
    end
    
    class StructuredFormatter < ::Logger::Formatter
      def call(severity, timestamp, progname, msg)
        data = {
          timestamp: timestamp.iso8601,
          severity: severity,
          progname: progname
        }
        
        if msg.is_a?(Hash)
          data.merge!(msg)
        else
          data[:message] = msg
        end
        
        "#{data.to_json}\n"
      end
    end
    
    class PrettyFormatter < ::Logger::Formatter
      COLORS = {
        "DEBUG" => "\e[36m",  # Cyan
        "INFO"  => "\e[32m",  # Green
        "WARN"  => "\e[33m",  # Yellow
        "ERROR" => "\e[31m",  # Red
        "FATAL" => "\e[35m"   # Magenta
      }.freeze
      
      def call(severity, timestamp, progname, msg)
        color = COLORS[severity]
        reset = "\e[0m"
        
        formatted_time = timestamp.strftime("%Y-%m-%d %H:%M:%S.%L")
        
        if msg.is_a?(Hash)
          message = msg[:message] || "Event"
          metadata = msg.except(:message, :timestamp)
          
          output = "#{color}[#{formatted_time}] [#{severity}] [SolidNotify]#{reset} #{message}"
          output += "\n  #{format_metadata(metadata)}" if metadata.any?
          output + "\n"
        else
          "#{color}[#{formatted_time}] [#{severity}] [SolidNotify]#{reset} #{msg}\n"
        end
      end
      
      private
      
      def format_metadata(metadata)
        metadata.map do |key, value|
          formatted_value = case value
                           when Hash, Array
                             value.to_json
                           else
                             value.to_s
                           end
          "#{key}=#{formatted_value}"
        end.join(" ")
      end
    end
    
    # Specialized loggers for different concerns
    
    class NotificationLogger < Logger
      def log_delivery(notification, event: :attempt, **metadata)
        data = {
          event: "notification_#{event}",
          notification_id: notification.id,
          channel: notification.channel,
          recipient: mask_recipient(notification.recipient),
          template: notification.template,
          retry_count: notification.retry_count
        }.merge(metadata)
        
        case event
        when :attempt
          info(data)
        when :success
          info(data)
        when :failure
          error(data)
        when :retry
          warn(data)
        end
      end
      
      private
      
      def mask_recipient(recipient)
        return nil unless recipient
        
        case recipient
        when /@/
          parts = recipient.split("@")
          "#{parts[0][0..1]}***@#{parts[1]}"
        when /^\+?\d/
          "#{recipient[0..3]}***#{recipient[-2..]}"
        else
          "#{recipient[0..2]}***"
        end
      end
    end
    
    class PerformanceLogger < Logger
      def log_timing(operation, duration_ms, **metadata)
        data = {
          event: "performance_timing",
          operation: operation,
          duration_ms: duration_ms,
          slow: duration_ms > slow_threshold_for(operation)
        }.merge(metadata)
        
        if data[:slow]
          warn(data.merge(message: "Slow operation detected"))
        else
          debug(data)
        end
      end
      
      def log_memory(operation, **metadata)
        gc_stat = GC.stat
        
        data = {
          event: "memory_usage",
          operation: operation,
          heap_allocated_pages: gc_stat[:heap_allocated_pages],
          heap_live_slots: gc_stat[:heap_live_slots],
          heap_free_slots: gc_stat[:heap_free_slots],
          total_allocated_objects: gc_stat[:total_allocated_objects],
          total_freed_objects: gc_stat[:total_freed_objects]
        }.merge(metadata)
        
        debug(data)
      end
      
      private
      
      def slow_threshold_for(operation)
        thresholds = {
          delivery: 5000,
          template_render: 1000,
          webhook_processing: 2000,
          database_query: 100
        }
        
        thresholds[operation] || 1000
      end
    end
    
    class ErrorLogger < Logger
      def log_exception(exception, context: {}, **metadata)
        data = {
          event: "exception",
          error_class: exception.class.name,
          error_message: exception.message,
          backtrace: clean_backtrace(exception.backtrace),
          context: context
        }.merge(metadata)
        
        error(data)
        
        # Also report to error tracking service if configured
        report_to_error_service(exception, data) if error_service_configured?
      end
      
      private
      
      def clean_backtrace(backtrace)
        return nil unless backtrace
        
        backtrace.first(10).map do |line|
          line.sub(Rails.root.to_s, "[APP]") if defined?(Rails.root)
        end
      end
      
      def error_service_configured?
        defined?(Sentry) || defined?(Rollbar) || defined?(Bugsnag)
      end
      
      def report_to_error_service(exception, context)
        if defined?(Sentry)
          Sentry.capture_exception(exception, extra: context)
        elsif defined?(Rollbar)
          Rollbar.error(exception, context)
        elsif defined?(Bugsnag)
          Bugsnag.notify(exception) do |report|
            report.add_metadata(:solid_notify, context)
          end
        end
      end
    end
  end
  
  # Module-level logger instance
  class << self
    def logger
      @logger ||= Logger.new
    end
    
    def logger=(new_logger)
      @logger = new_logger.is_a?(Logger) ? new_logger : Logger.new(logger: new_logger)
    end
    
    def notification_logger
      @notification_logger ||= Logger::NotificationLogger.new
    end
    
    def performance_logger
      @performance_logger ||= Logger::PerformanceLogger.new
    end
    
    def error_logger
      @error_logger ||= Logger::ErrorLogger.new
    end
  end
end