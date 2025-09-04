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
end