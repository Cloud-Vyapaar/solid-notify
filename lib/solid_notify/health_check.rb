# frozen_string_literal: true

module SolidNotify
  class HealthCheck
    attr_reader :checks, :results
    
    def initialize
      @checks = {}
      @results = {}
      register_default_checks
    end
    
    def register(name, &check)
      @checks[name] = check
    end
    
    def run(only: nil, except: nil)
      checks_to_run = filter_checks(only, except)
      @results = {}
      
      checks_to_run.each do |name, check|
        @results[name] = run_single_check(name, check)
      end
      
      summary = build_summary
      log_results(summary)
      
      summary
    end
    
    def healthy?
      run unless @results.any?
      @results.values.all? { |r| r[:status] == :healthy }
    end
    
    def to_json(*args)
      run unless @results.any?
      build_summary.to_json(*args)
    end
    
    private
    
    def register_default_checks
      # Database connectivity
      register(:database) do
        ActiveRecord::Base.connection.active?
        { status: :healthy, message: "Database connection active" }
      rescue => e
        { status: :unhealthy, message: "Database connection failed: #{e.message}" }
      end
      
      # Redis/Cache connectivity
      register(:cache) do
        SolidNotify::RailsCompat.cache.read("health_check_test")
        SolidNotify::RailsCompat.cache.write("health_check_test", Time.current, expires_in: 1.minute)
        { status: :healthy, message: "Cache is operational" }
      rescue => e
        { status: :unhealthy, message: "Cache failed: #{e.message}" }
      end
      
      # Job queue health
      register(:job_queue) do
        queue_depths = check_queue_depths
        
        if queue_depths[:notifications] > 1000
          { status: :degraded, message: "High queue depth: #{queue_depths[:notifications]}", data: queue_depths }
        else
          { status: :healthy, message: "Queue depths normal", data: queue_depths }
        end
      rescue => e
        { status: :unknown, message: "Could not check queue: #{e.message}" }
      end
      
      # Circuit breakers
      register(:circuit_breakers) do
        cb_status = CircuitBreakerManager.instance.status
        open_breakers = cb_status.select { |_, v| v[:state] == :open }
        
        if open_breakers.any?
          {
            status: :degraded,
            message: "Circuit breakers open: #{open_breakers.keys.join(', ')}",
            data: cb_status
          }
        else
          { status: :healthy, message: "All circuit breakers closed", data: cb_status }
        end
      rescue => e
        { status: :unknown, message: "Could not check circuit breakers: #{e.message}" }
      end
      
      # External service connectivity
      register(:external_services) do
        service_status = check_external_services
        unhealthy = service_status.select { |_, v| v != :reachable }
        
        if unhealthy.any?
          {
            status: :degraded,
            message: "Services unreachable: #{unhealthy.keys.join(', ')}",
            data: service_status
          }
        else
          { status: :healthy, message: "All external services reachable", data: service_status }
        end
      end
      
      # Disk space
      register(:disk_space) do
        usage = check_disk_usage
        
        if usage[:percent_used] > 90
          { status: :critical, message: "Disk space critical: #{usage[:percent_used]}% used", data: usage }
        elsif usage[:percent_used] > 80
          { status: :degraded, message: "Disk space warning: #{usage[:percent_used]}% used", data: usage }
        else
          { status: :healthy, message: "Disk space adequate", data: usage }
        end
      rescue => e
        { status: :unknown, message: "Could not check disk space: #{e.message}" }
      end
      
      # Memory usage
      register(:memory) do
        memory = check_memory_usage
        
        if memory[:percent_used] > 90
          { status: :critical, message: "Memory usage critical: #{memory[:percent_used]}%", data: memory }
        elsif memory[:percent_used] > 80
          { status: :degraded, message: "Memory usage high: #{memory[:percent_used]}%", data: memory }
        else
          { status: :healthy, message: "Memory usage normal", data: memory }
        end
      rescue => e
        { status: :unknown, message: "Could not check memory: #{e.message}" }
      end
      
      # Recent failures
      register(:recent_failures) do
        failure_rate = calculate_recent_failure_rate
        
        if failure_rate > 10
          { status: :critical, message: "High failure rate: #{failure_rate}%", data: { rate: failure_rate } }
        elsif failure_rate > 5
          { status: :degraded, message: "Elevated failure rate: #{failure_rate}%", data: { rate: failure_rate } }
        else
          { status: :healthy, message: "Failure rate acceptable", data: { rate: failure_rate } }
        end
      end
    end
    
    def filter_checks(only, except)
      checks_to_run = @checks.dup
      
      if only
        only_array = Array(only)
        checks_to_run.select! { |name, _| only_array.include?(name) }
      end
      
      if except
        except_array = Array(except)
        checks_to_run.reject! { |name, _| except_array.include?(name) }
      end
      
      checks_to_run
    end
    
    def run_single_check(name, check)
      start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond)
      
      result = check.call
      
      duration = Process.clock_gettime(Process::CLOCK_MONOTONIC, :millisecond) - start_time
      
      result.merge(duration_ms: duration, checked_at: Time.current)
    rescue => e
      {
        status: :error,
        message: "Check failed with error: #{e.message}",
        error: e.class.name,
        checked_at: Time.current
      }
    end
    
    def build_summary
      overall_status = determine_overall_status
      
      {
        status: overall_status,
        healthy: overall_status == :healthy,
        timestamp: Time.current.iso8601,
        checks: @results,
        summary: {
          total: @results.count,
          healthy: @results.count { |_, r| r[:status] == :healthy },
          degraded: @results.count { |_, r| r[:status] == :degraded },
          unhealthy: @results.count { |_, r| r[:status] == :unhealthy },
          critical: @results.count { |_, r| r[:status] == :critical },
          unknown: @results.count { |_, r| r[:status] == :unknown }
        }
      }
    end
    
    def determine_overall_status
      statuses = @results.values.map { |r| r[:status] }
      
      return :critical if statuses.include?(:critical)
      return :unhealthy if statuses.include?(:unhealthy)
      return :degraded if statuses.include?(:degraded)
      return :unknown if statuses.include?(:unknown)
      
      :healthy
    end
    
    def log_results(summary)
      Instrumentation.health_check_performed(summary[:status], summary[:checks])
      
      if summary[:status] == :healthy
        SolidNotify.logger.info("Health check passed", summary: summary[:summary])
      else
        SolidNotify.logger.warn("Health check issues detected", summary: summary)
      end
    end
    
    def check_queue_depths
      depths = {}
      
      if defined?(Sidekiq)
        require "sidekiq/api"
        depths[:notifications] = Sidekiq::Queue.new("notifications").size
        depths[:dead_letter] = Sidekiq::Queue.new("dead_letter_notifications").size
      elsif defined?(Resque)
        depths[:notifications] = Resque.size("notifications")
        depths[:dead_letter] = Resque.size("dead_letter_notifications")
      else
        # Fallback for other queue adapters
        depths[:notifications] = 0
        depths[:dead_letter] = 0
      end
      
      depths
    end
    
    def check_external_services
      services = {}
      
      # Check Twilio
      if SolidNotify.configuration.adapters.sms.account_sid
        services[:twilio] = check_twilio_connectivity
      end
      
      # Check Telegram
      if SolidNotify.configuration.adapters.telegram.bot_token
        services[:telegram] = check_telegram_connectivity
      end
      
      # Add other service checks as needed
      
      services
    end
    
    def check_twilio_connectivity
      # Simple connectivity check - could be enhanced
      uri = URI("https://api.twilio.com")
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 5) do |http|
        response = http.head("/")
        response.code.to_i < 500 ? :reachable : :error
      end
    rescue
      :unreachable
    end
    
    def check_telegram_connectivity
      bot_token = SolidNotify.configuration.adapters.telegram.bot_token
      uri = URI("https://api.telegram.org/bot#{bot_token}/getMe")
      
      response = Net::HTTP.get_response(uri)
      response.code.to_i == 200 ? :reachable : :error
    rescue
      :unreachable
    end
    
    def check_disk_usage
      if File.exist?("/")
        stat = Sys::Filesystem.stat("/")
        total = stat.blocks * stat.block_size
        used = (stat.blocks - stat.blocks_available) * stat.block_size
        
        {
          total_bytes: total,
          used_bytes: used,
          available_bytes: stat.blocks_available * stat.block_size,
          percent_used: ((used.to_f / total) * 100).round(2)
        }
      else
        { percent_used: 0 }
      end
    end
    
    def check_memory_usage
      if defined?(GetProcessMem)
        mem = GetProcessMem.new
        {
          used_mb: mem.mb,
          percent_used: mem.percent
        }
      else
        # Fallback
        { percent_used: 0 }
      end
    end
    
    def calculate_recent_failure_rate
      recent_notifications = Notification
        .where(created_at: 1.hour.ago..Time.current)
        .group(:status)
        .count
      
      total = recent_notifications.values.sum
      failed = recent_notifications["failed"] || 0
      
      return 0 if total.zero?
      
      ((failed.to_f / total) * 100).round(2)
    end
  end
  
  # Rack middleware for health check endpoint
  class HealthCheckMiddleware
    def initialize(app, path: "/health")
      @app = app
      @path = path
    end
    
    def call(env)
      if env["PATH_INFO"] == @path
        health_check = HealthCheck.new
        summary = health_check.run
        
        status = summary[:healthy] ? 200 : 503
        headers = { "Content-Type" => "application/json" }
        body = [summary.to_json]
        
        [status, headers, body]
      else
        @app.call(env)
      end
    end
  end
end