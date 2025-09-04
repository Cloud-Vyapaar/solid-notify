# frozen_string_literal: true

require "concurrent"

module SolidNotify
  class Metrics
    include Singleton
    
    METRICS = {
      # Counters
      notifications_sent: "Total notifications sent",
      notifications_delivered: "Successfully delivered notifications",
      notifications_failed: "Failed notifications",
      notifications_retried: "Retried notifications",
      notifications_dead_letter: "Notifications in dead letter queue",
      
      # Channel-specific counters
      email_sent: "Email notifications sent",
      sms_sent: "SMS notifications sent",
      telegram_sent: "Telegram notifications sent",
      whatsapp_sent: "WhatsApp notifications sent",
      
      # Performance metrics
      delivery_duration: "Notification delivery duration (ms)",
      template_render_duration: "Template rendering duration (ms)",
      queue_depth: "Current queue depth",
      
      # Error metrics
      validation_errors: "Validation errors",
      rate_limit_errors: "Rate limit errors",
      authentication_errors: "Authentication errors",
      
      # Circuit breaker metrics
      circuit_breaker_opens: "Circuit breaker open events",
      circuit_breaker_closes: "Circuit breaker close events"
    }.freeze
    
    attr_reader :store, :aggregator
    
    def initialize
      @store = Concurrent::Map.new
      @aggregator = MetricAggregator.new
      @enabled = true
      
      setup_subscribers
      reset_all
    end
    
    def increment(metric, value = 1, tags: {})
      return unless enabled?
      
      key = build_key(metric, tags)
      @store.compute(key) do |current|
        (current || 0) + value
      end
      
      @aggregator.record(metric, :counter, value, tags)
    end
    
    def gauge(metric, value, tags: {})
      return unless enabled?
      
      key = build_key(metric, tags)
      @store[key] = value
      
      @aggregator.record(metric, :gauge, value, tags)
    end
    
    def timing(metric, duration_ms, tags: {})
      return unless enabled?
      
      key = build_key(metric, tags)
      timings = (@store[key] ||= [])
      timings << duration_ms
      
      # Keep only last 100 timings to prevent memory bloat
      timings.shift while timings.length > 100
      
      @aggregator.record(metric, :timing, duration_ms, tags)
    end
    
    def measure(metric, tags: {})
      return yield unless enabled?
      
      start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
      result = yield
      duration = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond) - start_time
      
      timing(metric, duration, tags: tags)
      result
    end
    
    def get(metric, tags: {})
      key = build_key(metric, tags)
      @store[key]
    end
    
    def get_all
      @store.each_with_object({}) do |(key, value), result|
        result[key] = value
      end
    end
    
    def summary
      {
        totals: calculate_totals,
        by_channel: calculate_by_channel,
        performance: calculate_performance,
        errors: calculate_errors,
        circuit_breakers: calculate_circuit_breakers,
        aggregated: @aggregator.summary
      }
    end
    
    def reset(metric = nil)
      if metric
        @store.keys.select { |k| k.start_with?(metric.to_s) }.each do |key|
          @store.delete(key)
        end
      else
        reset_all
      end
    end
    
    def export(format: :json)
      data = summary
      
      case format
      when :json
        data.to_json
      when :prometheus
        export_prometheus(data)
      when :csv
        export_csv(data)
      else
        data
      end
    end
    
    def enabled?
      @enabled
    end
    
    def disable!
      @enabled = false
    end
    
    def enable!
      @enabled = true
    end
    
    private
    
    def setup_subscribers
      # Subscribe to instrumentation events
      Instrumentation.subscribe_to_all do |event|
        handle_event(event)
      end
    end
    
    def handle_event(event)
      case event.name
      when "deliver.solid_notify"
        increment(:notifications_sent, tags: { channel: event.payload[:channel] })
        increment("#{event.payload[:channel]}_sent".to_sym)
      when "delivered.solid_notify"
        increment(:notifications_delivered, tags: { channel: event.payload[:channel] })
        timing(:delivery_duration, event.duration, tags: { channel: event.payload[:channel] })
      when "failure.solid_notify"
        increment(:notifications_failed, tags: { channel: event.payload[:channel] })
      when "retry.solid_notify"
        increment(:notifications_retried, tags: { channel: event.payload[:channel] })
      when "dead_letter.solid_notify"
        increment(:notifications_dead_letter)
      when "template_render.solid_notify"
        timing(:template_render_duration, event.payload[:duration_ms])
      when "circuit_opened.solid_notify"
        increment(:circuit_breaker_opens, tags: { channel: event.payload[:channel] })
      when "circuit_closed.solid_notify"
        increment(:circuit_breaker_closes, tags: { channel: event.payload[:channel] })
      end
    end
    
    def build_key(metric, tags)
      return metric.to_s if tags.empty?
      
      tag_string = tags.sort.map { |k, v| "#{k}:#{v}" }.join(",")
      "#{metric}[#{tag_string}]"
    end
    
    def reset_all
      METRICS.keys.each do |metric|
        @store[metric.to_s] = 0
      end
    end
    
    def calculate_totals
      {
        sent: get(:notifications_sent) || 0,
        delivered: get(:notifications_delivered) || 0,
        failed: get(:notifications_failed) || 0,
        retried: get(:notifications_retried) || 0,
        dead_letter: get(:notifications_dead_letter) || 0,
        success_rate: calculate_success_rate
      }
    end
    
    def calculate_by_channel
      %w[email sms telegram whatsapp].each_with_object({}) do |channel, result|
        sent = get("#{channel}_sent") || 0
        delivered = get(:notifications_delivered, tags: { channel: channel }) || 0
        failed = get(:notifications_failed, tags: { channel: channel }) || 0
        
        result[channel] = {
          sent: sent,
          delivered: delivered,
          failed: failed,
          success_rate: sent > 0 ? (delivered.to_f / sent * 100).round(2) : 0
        }
      end
    end
    
    def calculate_performance
      delivery_timings = @store.select { |k, _| k.start_with?("delivery_duration") }
                              .values.flatten
      template_timings = get(:template_render_duration) || []
      
      {
        avg_delivery_time: average(delivery_timings),
        p95_delivery_time: percentile(delivery_timings, 95),
        p99_delivery_time: percentile(delivery_timings, 99),
        avg_template_render_time: average(template_timings),
        current_queue_depth: get(:queue_depth) || 0
      }
    end
    
    def calculate_errors
      {
        validation: get(:validation_errors) || 0,
        rate_limit: get(:rate_limit_errors) || 0,
        authentication: get(:authentication_errors) || 0,
        total: (get(:validation_errors) || 0) +
               (get(:rate_limit_errors) || 0) +
               (get(:authentication_errors) || 0)
      }
    end
    
    def calculate_circuit_breakers
      {
        opens: get(:circuit_breaker_opens) || 0,
        closes: get(:circuit_breaker_closes) || 0,
        current_open: CircuitBreakerManager.instance.status.count { |_, v| v[:state] == :open }
      }
    end
    
    def calculate_success_rate
      sent = get(:notifications_sent) || 0
      delivered = get(:notifications_delivered) || 0
      
      return 0 if sent.zero?
      (delivered.to_f / sent * 100).round(2)
    end
    
    def average(values)
      return 0 if values.empty?
      (values.sum.to_f / values.length).round(2)
    end
    
    def percentile(values, percentile)
      return 0 if values.empty?
      
      sorted = values.sort
      index = (percentile / 100.0 * sorted.length).ceil - 1
      sorted[index] || sorted.last
    end
    
    def export_prometheus(data)
      lines = []
      
      # Counters
      data[:totals].each do |metric, value|
        next if metric == :success_rate
        lines << "solid_notify_#{metric}_total #{value}"
      end
      
      # Channel metrics
      data[:by_channel].each do |channel, metrics|
        metrics.each do |metric, value|
          next if metric == :success_rate
          lines << "solid_notify_#{channel}_#{metric}_total #{value}"
        end
      end
      
      # Performance metrics
      data[:performance].each do |metric, value|
        lines << "solid_notify_#{metric}_milliseconds #{value}"
      end
      
      lines.join("\n")
    end
    
    def export_csv(data)
      require "csv"
      
      CSV.generate do |csv|
        csv << ["Metric", "Value", "Unit"]
        
        data[:totals].each do |metric, value|
          unit = metric == :success_rate ? "%" : "count"
          csv << ["notifications_#{metric}", value, unit]
        end
        
        data[:by_channel].each do |channel, metrics|
          metrics.each do |metric, value|
            unit = metric == :success_rate ? "%" : "count"
            csv << ["#{channel}_#{metric}", value, unit]
          end
        end
      end
    end
    
    class MetricAggregator
      def initialize
        @data = Concurrent::Map.new
      end
      
      def record(metric, type, value, tags)
        key = "#{metric}:#{type}"
        @data.compute(key) do |current|
          current ||= { values: [], tags: Set.new }
          current[:values] << value
          current[:tags].merge(tags.keys) if tags.any?
          current
        end
      end
      
      def summary
        @data.each_with_object({}) do |(key, data), result|
          metric, type = key.split(":")
          
          result[metric] ||= {}
          result[metric][type] = {
            count: data[:values].length,
            sum: data[:values].sum,
            avg: data[:values].sum.to_f / data[:values].length,
            min: data[:values].min,
            max: data[:values].max,
            tags: data[:tags].to_a
          }
        end
      end
    end
  end
end