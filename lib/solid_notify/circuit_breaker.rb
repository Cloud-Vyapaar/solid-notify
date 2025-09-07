# frozen_string_literal: true

require 'monitor'
require 'active_support/core_ext/numeric/time'
require 'active_support/core_ext/time/calculations'

module SolidNotify
  class CircuitBreaker
    STATES = %i[closed open half_open].freeze
    
    attr_reader :name, :state, :failure_count, :last_failure_time
    
    def initialize(name, options = {})
      @name = name
      @state = :closed
      @failure_count = 0
      @last_failure_time = nil
      @success_count = 0
      
      @failure_threshold = options[:failure_threshold] || 5
      @success_threshold = options[:success_threshold] || 2
      @timeout = options[:timeout] || 60.seconds
      @half_open_timeout = options[:half_open_timeout] || 30.seconds
      
      @monitor = Monitor.new
      @on_state_change = options[:on_state_change]
    end
    
    def call
      @monitor.synchronize do
        if open? && !timeout_expired?
          raise CircuitOpenError, "Circuit breaker is open for #{name}"
        end
        
        transition_to_half_open if open? && timeout_expired?
      end
      
      begin
        result = yield
        on_success
        result
      rescue => e
        on_failure(e)
        raise
      end
    end
    
    def open?
      state == :open
    end
    
    def closed?
      state == :closed
    end
    
    def half_open?
      state == :half_open
    end
    
    def reset
      @monitor.synchronize do
        @state = :closed
        @failure_count = 0
        @success_count = 0
        @last_failure_time = nil
        notify_state_change(:closed)
      end
    end
    
    def trip
      @monitor.synchronize do
        @state = :open
        @last_failure_time = Time.current
        notify_state_change(:open)
      end
    end
    
    private
    
    def on_success
      @monitor.synchronize do
        case state
        when :half_open
          @success_count += 1
          if @success_count >= @success_threshold
            transition_to_closed
          end
        when :closed
          @failure_count = 0
        end
      end
    end
    
    def on_failure(error)
      @monitor.synchronize do
        @failure_count += 1
        @last_failure_time = Time.current
        
        case state
        when :closed
          if @failure_count >= @failure_threshold
            trip
            log_circuit_open(error)
          end
        when :half_open
          trip
          log_circuit_open(error)
        end
      end
    end
    
    def transition_to_half_open
      @monitor.synchronize do
        return unless open?
        
        @state = :half_open
        @success_count = 0
        @failure_count = 0
        notify_state_change(:half_open)
        
        SolidNotify::RailsCompat.logger.info("Circuit breaker #{name} transitioned to half-open")
      end
    end
    
    def transition_to_closed
      @state = :closed
      @failure_count = 0
      @success_count = 0
      @last_failure_time = nil
      notify_state_change(:closed)
      
      SolidNotify::RailsCompat.logger.info("Circuit breaker #{name} closed")
    end
    
    def timeout_expired?
      return false unless @last_failure_time
      
      timeout = half_open? ? @half_open_timeout : @timeout
      Time.current - @last_failure_time >= timeout
    end
    
    def notify_state_change(new_state)
      @on_state_change&.call(name, new_state)
      
      ActiveSupport::Notifications.instrument(
        "circuit_breaker.solid_notify",
        name: name,
        state: new_state,
        failure_count: @failure_count
      )
    end
    
    def log_circuit_open(error)
      SolidNotify::RailsCompat.logger.error(
        "Circuit breaker #{name} opened after #{@failure_count} failures. " \
        "Last error: #{error.class} - #{error.message}"
      )
    end
  end
  
end