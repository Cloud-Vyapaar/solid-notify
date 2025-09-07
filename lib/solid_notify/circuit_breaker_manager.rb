# frozen_string_literal: true

module SolidNotify
  class CircuitBreakerManager
    include Singleton
    
    def initialize
      @breakers = Concurrent::Map.new
      @config = SolidNotify.configuration
    end
    
    def breaker_for(channel)
      @breakers.compute_if_absent(channel.to_s) do
        CircuitBreaker.new(
          "#{channel}_adapter",
          failure_threshold: @config.circuit_breaker_threshold,
          timeout: @config.circuit_breaker_timeout,
          on_state_change: method(:on_state_change)
        )
      end
    end
    
    def call(channel, &block)
      breaker_for(channel).call(&block)
    end
    
    def reset(channel)
      breaker_for(channel).reset
    end
    
    def reset_all
      @breakers.values.each(&:reset)
    end
    
    def status
      @breakers.each_with_object({}) do |(channel, breaker), hash|
        hash[channel] = {
          state: breaker.state,
          failure_count: breaker.failure_count,
          last_failure: breaker.last_failure_time
        }
      end
    end
    
    def open?(channel)
      breaker_for(channel).open?
    end
    
    def closed?(channel)
      breaker_for(channel).closed?
    end
    
    def half_open?(channel)
      breaker_for(channel).half_open?
    end
    
    private
    
    def on_state_change(breaker_name, new_state)
      SolidNotify::RailsCompat.logger.tagged("CircuitBreaker") do
        SolidNotify::RailsCompat.logger.info("#{breaker_name} changed state to #{new_state}")
      end
      
      # Store state in cache for distributed systems
      SolidNotify::RailsCompat.cache.write(
        "solid_notify:circuit_breaker:#{breaker_name}:state",
        new_state,
        expires_in: 1.hour
      )
      
      # Notify administrators if circuit opens
      if new_state == :open && @config.notify_on_circuit_open
        notify_circuit_open(breaker_name)
      end
    end
    
    def notify_circuit_open(breaker_name)
      return unless @config.admin_emails.present?
      
      # This would typically send an admin notification
      # For now, just log it
      SolidNotify::RailsCompat.logger.error("ALERT: Circuit breaker #{breaker_name} is now OPEN")
    end
  end
end