# frozen_string_literal: true

module SolidNotify
  class PerformanceMonitor
    include Singleton
    
    attr_reader :trackers, :thresholds
    
    def initialize
      @trackers = Concurrent::Map.new
      @thresholds = default_thresholds
      @enabled = true
      
      setup_monitoring
    end
    
    def track(operation, &block)
      return yield unless enabled?
      
      tracker = start_tracking(operation)
      
      begin
        result = yield
        complete_tracking(tracker, :success)
        result
      rescue => e
        complete_tracking(tracker, :error, error: e)
        raise
      end
    end
    
    def measure_delivery(notification, &block)
      track("delivery:#{notification.channel}") do
        measure_with_stages(notification, &block)
      end
    end
    
    def measure_template_render(channel, template, &block)
      track("template:#{channel}:#{template}", &block)
    end
    
    def measure_webhook_processing(provider, &block)
      track("webhook:#{provider}", &block)
    end
    
    def report
      {
        operations: operation_stats,
        slowest_operations: slowest_operations,
        error_rates: error_rates,
        current_operations: current_operations,
        memory: memory_stats,
        throughput: throughput_stats
      }
    end
    
    def slow_operations(threshold_multiplier = 1.0)
      @trackers.values.select do |tracker|
        next false unless tracker[:completed]
        
        duration = tracker[:duration]
        threshold = @thresholds[tracker[:operation_type]] || 1000
        duration > (threshold * threshold_multiplier)
      end
    end
    
    def reset
      @trackers.clear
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
    
    def default_thresholds
      {
        delivery: 5000,           # 5 seconds
        template: 1000,           # 1 second
        webhook: 2000,            # 2 seconds
        database: 100,            # 100ms
        api_call: 3000,           # 3 seconds
        job_processing: 10000     # 10 seconds
      }
    end
    
    def setup_monitoring
      # Subscribe to ActiveSupport notifications
      ActiveSupport::Notifications.subscribe(/solid_notify$/) do |name, start, finish, id, payload|
        duration = (finish - start) * 1000 # Convert to milliseconds
        
        track_notification_event(name, duration, payload)
      end
      
      # Monitor ActiveJob performance if available
      if defined?(ActiveJob)
        ActiveSupport::Notifications.subscribe("perform.active_job") do |name, start, finish, id, payload|
          next unless payload[:job].class.name.start_with?("SolidNotify::")
          
          duration = (finish - start) * 1000
          track_job_performance(payload[:job], duration)
        end
      end
    end
    
    def start_tracking(operation)
      tracker = {
        id: SecureRandom.uuid,
        operation: operation,
        operation_type: extract_operation_type(operation),
        started_at: Time.current,
        thread_id: Thread.current.object_id,
        memory_before: current_memory_usage,
        completed: false
      }
      
      @trackers[tracker[:id]] = tracker
      tracker
    end
    
    def complete_tracking(tracker, status, error: nil)
      tracker[:completed] = true
      tracker[:completed_at] = Time.current
      tracker[:duration] = (tracker[:completed_at] - tracker[:started_at]) * 1000
      tracker[:status] = status
      tracker[:error] = error.class.name if error
      tracker[:memory_after] = current_memory_usage
      tracker[:memory_delta] = tracker[:memory_after] - tracker[:memory_before]
      
      log_if_slow(tracker)
      record_metrics(tracker)
      
      # Clean up old completed trackers
      cleanup_old_trackers
    end
    
    def measure_with_stages(notification, &block)
      stages = {}
      
      # Track overall time
      start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
      
      # Measure preparation stage
      stages[:preparation] = measure_stage do
        yield :preparation if block_given?
      end
      
      # Measure delivery stage
      stages[:delivery] = measure_stage do
        result = yield :delivery
        result
      end
      
      # Measure cleanup stage
      stages[:cleanup] = measure_stage do
        yield :cleanup if block_given?
      end
      
      total_time = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond) - start_time
      
      record_stage_metrics(notification, stages, total_time)
    end
    
    def measure_stage(&block)
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
      yield
      Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond) - start
    end
    
    def extract_operation_type(operation)
      operation.to_s.split(":").first.to_sym
    end
    
    def current_memory_usage
      # Get current process memory usage in KB
      if defined?(GetProcessMem)
        GetProcessMem.new.kb
      else
        # Fallback to reading from /proc on Linux
        if File.exist?("/proc/#{Process.pid}/status")
          File.read("/proc/#{Process.pid}/status").match(/VmRSS:\s+(\d+)/)[1].to_i
        else
          0
        end
      end
    end
    
    def log_if_slow(tracker)
      threshold = @thresholds[tracker[:operation_type]] || 1000
      
      if tracker[:duration] > threshold
        SolidNotify.performance_logger.log_timing(
          tracker[:operation],
          tracker[:duration],
          slow: true,
          threshold: threshold,
          memory_delta: tracker[:memory_delta]
        )
        
        Instrumentation.slow_delivery_detected(
          OpenStruct.new(id: tracker[:id], channel: tracker[:operation_type]),
          tracker[:duration]
        )
      end
    end
    
    def record_metrics(tracker)
      Metrics.instance.timing(
        "operation_duration",
        tracker[:duration],
        tags: {
          operation: tracker[:operation_type],
          status: tracker[:status]
        }
      )
      
      if tracker[:memory_delta] > 0
        Metrics.instance.gauge(
          "memory_delta",
          tracker[:memory_delta],
          tags: { operation: tracker[:operation_type] }
        )
      end
    end
    
    def record_stage_metrics(notification, stages, total_time)
      stages.each do |stage, duration|
        Metrics.instance.timing(
          "stage_duration",
          duration,
          tags: {
            channel: notification.channel,
            stage: stage
          }
        )
      end
      
      Metrics.instance.timing(
        "total_processing_time",
        total_time,
        tags: { channel: notification.channel }
      )
    end
    
    def track_notification_event(name, duration, payload)
      operation_type = name.split(".").first.to_sym
      
      Metrics.instance.timing(
        "event_duration",
        duration,
        tags: {
          event: operation_type,
          channel: payload[:channel]
        }
      )
    end
    
    def track_job_performance(job, duration)
      job_name = job.class.name.split("::").last
      
      Metrics.instance.timing(
        "job_duration",
        duration,
        tags: { job: job_name }
      )
      
      if duration > @thresholds[:job_processing]
        SolidNotify.logger.warn(
          "Slow job detected",
          job: job_name,
          duration_ms: duration,
          arguments: job.arguments
        )
      end
    end
    
    def cleanup_old_trackers
      cutoff_time = 1.hour.ago
      
      @trackers.each do |id, tracker|
        next unless tracker[:completed]
        next unless tracker[:completed_at] < cutoff_time
        
        @trackers.delete(id)
      end
    end
    
    def operation_stats
      grouped = @trackers.values.group_by { |t| t[:operation_type] }
      
      grouped.transform_values do |trackers|
        durations = trackers.map { |t| t[:duration] }.compact
        
        {
          count: trackers.count,
          avg_duration: durations.empty? ? 0 : durations.sum / durations.length,
          min_duration: durations.min || 0,
          max_duration: durations.max || 0,
          error_count: trackers.count { |t| t[:status] == :error }
        }
      end
    end
    
    def slowest_operations(limit = 10)
      @trackers.values
              .select { |t| t[:completed] && t[:duration] }
              .sort_by { |t| -t[:duration] }
              .first(limit)
              .map do |tracker|
                {
                  operation: tracker[:operation],
                  duration: tracker[:duration],
                  started_at: tracker[:started_at],
                  memory_delta: tracker[:memory_delta]
                }
              end
    end
    
    def error_rates
      grouped = @trackers.values.group_by { |t| t[:operation_type] }
      
      grouped.transform_values do |trackers|
        total = trackers.count
        errors = trackers.count { |t| t[:status] == :error }
        
        {
          total: total,
          errors: errors,
          rate: total > 0 ? (errors.to_f / total * 100).round(2) : 0
        }
      end
    end
    
    def current_operations
      @trackers.values
              .reject { |t| t[:completed] }
              .map do |tracker|
                {
                  operation: tracker[:operation],
                  started_at: tracker[:started_at],
                  elapsed: (Time.current - tracker[:started_at]) * 1000,
                  thread_id: tracker[:thread_id]
                }
              end
    end
    
    def memory_stats
      memory_deltas = @trackers.values
                              .select { |t| t[:memory_delta] }
                              .map { |t| t[:memory_delta] }
      
      {
        current_usage: current_memory_usage,
        total_allocated: memory_deltas.select { |d| d > 0 }.sum,
        total_freed: memory_deltas.select { |d| d < 0 }.sum.abs,
        largest_allocation: memory_deltas.max || 0
      }
    end
    
    def throughput_stats
      recent_trackers = @trackers.values.select do |t|
        t[:completed] && t[:completed_at] > 1.minute.ago
      end
      
      grouped = recent_trackers.group_by { |t| t[:operation_type] }
      
      grouped.transform_values do |trackers|
        {
          per_minute: trackers.count,
          per_second: trackers.count / 60.0
        }
      end
    end
  end
end