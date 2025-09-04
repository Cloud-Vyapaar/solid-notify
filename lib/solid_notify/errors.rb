# frozen_string_literal: true

module SolidNotify
  class Error < StandardError; end
  
  class ConfigurationError < Error; end
  
  class ValidationError < Error; end
  
  class DeliveryError < Error; end
  
  class AdapterError < Error; end
  
  class UnsupportedChannelError < Error; end
  
  class TemplateError < Error; end
  
  class RateLimitError < Error; end
  
  class WebhookError < Error; end
  
  class AuthenticationError < Error; end
  
  class TimeoutError < Error; end
  
  class CircuitBreakerError < Error; end
  
  class CircuitOpenError < CircuitBreakerError; end
  
  class PermanentFailureError < Error; end
  
  class TemporaryFailureError < Error
    attr_reader :retry_after
    
    def initialize(message = nil, retry_after: nil)
      super(message)
      @retry_after = retry_after
    end
  end
  
  class RateLimitError < Error
    attr_reader :retry_after
    
    def initialize(message = nil, retry_after: nil)
      super(message)
      @retry_after = retry_after
    end
  end
  
  class DeadLetterError < Error; end
end