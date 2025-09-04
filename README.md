# SolidNotify

A robust, multi-channel notification system for Rails applications. SolidNotify provides a unified interface for sending notifications through Email, SMS, Telegram, and WhatsApp with built-in retry logic, template support, and delivery tracking.

## Features

- 📨 **Multi-channel Support**: Email, SMS, Telegram, WhatsApp
- 🔄 **Advanced Retry Logic**: Exponential backoff with jitter, per-channel strategies
- 📝 **Template System**: ERB-based templates with data binding
- 📊 **Delivery Tracking**: Complete notification history and status tracking
- 🔒 **Security**: Webhook signature verification, rate limiting
- ⚡ **Performance**: Background job processing with priority queues
- 🎯 **Idempotency**: Prevent duplicate notifications
- 📈 **Monitoring**: ActiveSupport instrumentation and structured logging
- 🔌 **Circuit Breaker**: Automatic provider failure protection
- 💀 **Dead Letter Queue**: Failed notification handling and recovery
- ⏱️ **Smart Retries**: Customizable retry strategies per channel

## Installation

Add this line to your application's Gemfile:

```ruby
gem 'solid_notify'
```

And then execute:

```bash
$ bundle install
```

Run the installation generator:

```bash
$ rails generate solid_notify:install
$ rails db:migrate
```

## Configuration

Configure SolidNotify in `config/initializers/solid_notify.rb`:

```ruby
SolidNotify.configure do |config|
  # Basic settings
  config.max_retries = 5
  config.retry_delays = [0, 3, 30, 300, 1800] # seconds
  config.queue_name = "notifications"
  
  # Circuit breaker settings
  config.circuit_breaker_threshold = 5
  config.circuit_breaker_timeout = 5.minutes
  
  # Dead letter queue settings
  config.dead_letter_threshold = 10
  config.notify_on_dead_letter = true
  config.admin_emails = ["admin@example.com"]
  
  # Email settings with retry strategy
  config.adapters.email.from_address = "notifications@example.com"
  config.adapters.email.smtp_settings = {
    address: "smtp.gmail.com",
    port: 587,
    # ... other SMTP settings
  }
  config.adapters.email.retry_strategy.max_retries = 3
  config.adapters.email.retry_strategy.backoff = :exponential
  
  # SMS settings (Twilio) with retry strategy
  config.adapters.sms.account_sid = Rails.application.credentials.twilio[:account_sid]
  config.adapters.sms.auth_token = Rails.application.credentials.twilio[:auth_token]
  config.adapters.sms.from_number = "+1234567890"
  config.adapters.sms.retry_strategy.max_retries = 5
  config.adapters.sms.retry_strategy.backoff = :exponential_with_jitter
  
  # Telegram settings
  config.adapters.telegram.bot_token = Rails.application.credentials.telegram[:bot_token]
  
  # WhatsApp settings
  config.adapters.whatsapp.api_key = Rails.application.credentials.whatsapp[:api_key]
  config.adapters.whatsapp.from_number = "+1234567890"
end
```

## Usage

### Basic Notification

```ruby
# Send an email
SolidNotify.notify(
  recipient: "user@example.com",
  message: "Welcome to our service!",
  via: :email
)

# Send an SMS
SolidNotify.notify(
  recipient: "+1234567890",
  message: "Your verification code is 123456",
  via: :sms
)

# Send a Telegram message
SolidNotify.notify(
  recipient: "123456789", # Telegram chat ID
  message: "New order received!",
  via: :telegram
)

# Send a WhatsApp message  
SolidNotify.notify(
  recipient: "+1234567890",
  message: "Your appointment is confirmed",
  via: :whatsapp
)
```

### Using Templates

#### Generate Templates

Use the built-in generator to create templates:

```bash
# Generate an email template
rails generate solid_notify:template email welcome

# Generate with specific format
rails generate solid_notify:template telegram alert --format=markdown

# Generate localized template
rails generate solid_notify:template sms reminder --locale=es
```

#### Template Structure

Templates are stored in `app/views/solid_notify/[channel]/`:

```
app/views/solid_notify/
├── email/
│   ├── welcome.html.erb     # HTML version
│   ├── welcome.text.erb     # Plain text version
│   └── es/                  # Localized templates
│       └── welcome.html.erb
├── sms/
│   └── verification.erb
├── telegram/
│   └── alert.md.erb
└── whatsapp/
    └── order_confirmation.erb
```

#### Email Template Example

```erb
<!DOCTYPE html>
<html>
<head>
  <title><%= @subject %></title>
</head>
<body>
  <h1>Welcome <%= @name %>!</h1>
  <p><%= @message %></p>
  
  <% if @action_url %>
    <a href="<%= @action_url %>" style="...">
      <%= @action_text || "Take Action" %>
    </a>
  <% end %>
</body>
</html>
```

#### Send with Template

```ruby
SolidNotify.notify(
  recipient: "user@example.com",
  via: :email,
  template: "welcome",
  template_data: {
    name: "John Doe",
    subject: "Welcome to Our Service",
    message: "Your account is now active.",
    action_url: "https://app.example.com/login",
    action_text: "Sign In"
  }
)
```

#### Template Helpers

Templates have access to Rails helpers:

```erb
<!-- Formatting helpers -->
<%= format_currency(@amount, "USD") %>
<%= format_date(@date, :long) %>
<%= format_time(@time, :short) %>

<!-- Translation helpers -->
<%= t("notifications.welcome.title") %>
<%= l(@date, format: :long) %>

<!-- URL helpers -->
<%= link_to "Click here", @url %>

<!-- Render partials -->
<%= render "header", title: @title %>
```

#### Template Preview

```ruby
# Preview templates in development
preview = SolidNotify::TemplatePreview.new("email", "welcome")
html = preview.render(name: "John")

# Start preview server
SolidNotify::TemplatePreviewServer.start(port: 3030)
# Visit http://localhost:3030 to preview all templates

# Rails mailer preview (for emails)
# Visit http://localhost:3000/rails/mailers/
```

#### Template Security

- Automatic HTML escaping in email templates
- Content Security Policy headers added
- Script tag sanitization
- XSS prevention for user input

```ruby
# User input is automatically escaped
template_data = {
  user_input: "<script>alert('XSS')</script>"
}
# Renders as: &lt;script&gt;alert('XSS')&lt;/script&gt;
```

### Batch Notifications

```ruby
SolidNotify.notify_batch(
  recipients: ["user1@example.com", "user2@example.com"],
  message: "System maintenance scheduled",
  via: :email
)
```

### Scheduled Notifications

```ruby
# Send notification at a specific time
SolidNotify.notify_at(
  1.week.from_now,
  recipient: "user@example.com",
  message: "Subscription renewal reminder",
  via: :email
)
```

### Idempotency

Prevent duplicate notifications:

```ruby
SolidNotify.notify(
  recipient: "user@example.com",
  message: "Payment received",
  via: :email,
  idempotency_key: "payment_#{payment.id}"
)
```

## Channel-Specific Features

### Email Adapter

```ruby
# Send HTML email with attachments
SolidNotify.notify(
  recipient: "user@example.com",
  via: :email,
  template: "welcome",
  template_data: { name: "John", format: "html" },
  metadata: {
    subject: "Welcome to Our Service",
    attachments: [
      { filename: "guide.pdf", content: pdf_data }
    ]
  }
)

# Configure email settings
SolidNotify.configure do |config|
  config.adapters.email.delivery_method = :smtp
  config.adapters.email.smtp_settings = {
    address: "smtp.gmail.com",
    port: 587,
    user_name: "your_email@gmail.com",
    password: "your_password",
    authentication: "plain",
    enable_starttls_auto: true
  }
end
```

### SMS Adapter (Twilio)

```ruby
# Send SMS with automatic message segmentation
SolidNotify.notify(
  recipient: "+15551234567",
  message: long_message, # Will be automatically segmented if > 160 chars
  via: :sms
)

# SMS configuration
config.adapters.sms.account_sid = ENV["TWILIO_ACCOUNT_SID"]
config.adapters.sms.auth_token = ENV["TWILIO_AUTH_TOKEN"]
config.adapters.sms.from_number = "+15559876543"
config.adapters.sms.status_callback_url = "https://yourapp.com/solid_notify/webhooks/twilio/status"
```

### Telegram Adapter

```ruby
# Send message with Markdown formatting
SolidNotify.notify(
  recipient: "@username", # or chat_id like "123456789"
  message: "*Bold text* and _italic text_",
  via: :telegram
)

# Send photo with caption
SolidNotify.notify(
  recipient: "123456789",
  message: "Check out this photo!",
  via: :telegram,
  metadata: {
    photo: "https://example.com/image.jpg"
  }
)

# Send document
SolidNotify.notify(
  recipient: "123456789",
  message: "Here's the report",
  via: :telegram,
  metadata: {
    document: "https://example.com/report.pdf"
  }
)

# Telegram configuration
config.adapters.telegram.bot_token = ENV["TELEGRAM_BOT_TOKEN"]
config.adapters.telegram.parse_mode = "Markdown" # or "HTML", "MarkdownV2"
config.adapters.telegram.disable_notification = false
```

### WhatsApp Adapter

```ruby
# Send WhatsApp message (requires 24-hour session window)
SolidNotify.notify(
  recipient: "+15551234567",
  message: "Your order has been shipped!",
  via: :whatsapp
)

# Send template message (no session window required)
SolidNotify.notify(
  recipient: "+15551234567",
  via: :whatsapp,
  template: "order_confirmation",
  template_data: {
    body_params: ["Order #12345", "$99.99"]
  }
)

# Send media message
SolidNotify.notify(
  recipient: "+15551234567",
  message: "Product image",
  via: :whatsapp,
  metadata: {
    media_url: "https://example.com/product.jpg"
  }
)

# WhatsApp configuration (Twilio)
config.adapters.whatsapp.provider = :twilio
config.adapters.whatsapp.from_number = "+14155238886" # Twilio WhatsApp number
# Uses same account_sid and auth_token as SMS adapter

# WhatsApp configuration (Generic Business API)
config.adapters.whatsapp.provider = :generic
config.adapters.whatsapp.api_url = "https://graph.facebook.com/v17.0/PHONE_NUMBER_ID"
config.adapters.whatsapp.api_key = ENV["WHATSAPP_API_KEY"]
```

## Monitoring

### ActiveSupport Notifications

Subscribe to notification events:

```ruby
# Delivery events
ActiveSupport::Notifications.subscribe("deliver.solid_notify") do |*args|
  event = ActiveSupport::Notifications::Event.new(*args)
  Rails.logger.info "Notification delivered in #{event.duration}ms"
end

# Circuit breaker events
ActiveSupport::Notifications.subscribe("circuit_breaker.solid_notify") do |*args|
  event = ActiveSupport::Notifications::Event.new(*args)
  Rails.logger.warn "Circuit breaker #{event.payload[:name]} is #{event.payload[:state]}"
end

# Dead letter events
ActiveSupport::Notifications.subscribe("dead_letter.solid_notify") do |*args|
  event = ActiveSupport::Notifications::Event.new(*args)
  Rails.logger.error "Notification #{event.payload[:notification_id]} sent to dead letter queue"
end
```

### Check Notification Status

```ruby
notification = SolidNotify.notify(...)

# Check status
notification.delivered? # => true/false
notification.failed?    # => true/false
notification.pending?   # => true/false

# Query notifications
SolidNotify::Notification.for_recipient("user@example.com")
SolidNotify::Notification.failed.recent
```

## Testing

Add test helpers to your `spec/rails_helper.rb`:

```ruby
require "solid_notify/test_helper"

RSpec.configure do |config|
  config.include SolidNotify::TestHelper
end
```

Use in tests:

```ruby
it "sends welcome email" do
  expect {
    UserMailer.welcome(user).deliver_now
  }.to change { SolidNotify::Notification.count }.by(1)
  
  assert_notification_sent(
    channel: "email",
    recipient: user.email
  )
end
```

## Error Handling

SolidNotify provides specific error classes:

```ruby
begin
  SolidNotify.notify(...)
rescue SolidNotify::ValidationError => e
  # Handle validation errors
rescue SolidNotify::DeliveryError => e
  # Handle delivery failures
rescue SolidNotify::RateLimitError => e
  # Handle rate limiting
  retry_after = e.retry_after # Get retry delay
rescue SolidNotify::CircuitOpenError => e
  # Circuit breaker is open for this channel
rescue SolidNotify::TemporaryFailureError => e
  # Temporary failure, will be retried
rescue SolidNotify::PermanentFailureError => e
  # Permanent failure, won't be retried
end
```

## Webhook Endpoints

Mount the engine in `config/routes.rb`:

```ruby
mount SolidNotify::Engine => "/solid_notify"
```

This provides webhook endpoints for delivery status callbacks:
- `/solid_notify/webhooks/twilio/status` - Twilio SMS/WhatsApp status callbacks
- `/solid_notify/webhooks/telegram/update` - Telegram bot updates
- `/solid_notify/webhooks/telegram/:secret_token` - Telegram with secret token

### Configuring Webhooks

```ruby
# Twilio webhook configuration
config.adapters.sms.status_callback_url = "https://yourapp.com/solid_notify/webhooks/twilio/status"
config.adapters.whatsapp.webhook_url = "https://yourapp.com/solid_notify/webhooks/twilio/status"

# Telegram webhook setup (run once)
bot_token = config.adapters.telegram.bot_token
secret = SecureRandom.hex(32)
webhook_url = "https://yourapp.com/solid_notify/webhooks/telegram/#{secret}"

# Set webhook via Telegram API
uri = URI("https://api.telegram.org/bot#{bot_token}/setWebhook")
Net::HTTP.post_form(uri, { url: webhook_url })
```

## Advanced Features

### Rate Limiting

Configure per-recipient and global rate limits:

```ruby
config.rate_limits.per_recipient = 100 # per day
config.rate_limits.per_hour = 1000
```

### Circuit Breaker

Automatic circuit breaking for failing providers:

```ruby
config.circuit_breaker_threshold = 5      # Failures before opening
config.circuit_breaker_timeout = 5.minutes # Time before retry

# Check circuit breaker status
SolidNotify::CircuitBreakerManager.instance.status
# => { "email" => { state: :closed, failure_count: 0 } }

# Manually reset circuit breaker
SolidNotify::CircuitBreakerManager.instance.reset("email")
```

### Dead Letter Queue

Handle notifications that fail after maximum retries:

```ruby
config.dead_letter_threshold = 10
config.notify_on_dead_letter = true
config.admin_emails = ["ops@example.com"]

# Query dead letter notifications
SolidNotify::Notification.where(status: "dead_letter")

# Retry dead letter notifications
notification = SolidNotify::Notification.find(id)
SolidNotify::NotificationDeliveryJob.perform_later(notification.id)
```

### Per-Channel Retry Strategies

Configure different retry strategies per channel:

```ruby
# Email: 3 retries with exponential backoff
config.adapters.email.retry_strategy.max_retries = 3
config.adapters.email.retry_strategy.backoff = :exponential

# SMS: 5 retries with exponential backoff and jitter
config.adapters.sms.retry_strategy.max_retries = 5
config.adapters.sms.retry_strategy.backoff = :exponential_with_jitter
config.adapters.sms.retry_strategy.randomization_factor = 0.2

# Telegram: 3 retries with linear backoff
config.adapters.telegram.retry_strategy.max_retries = 3
config.adapters.telegram.retry_strategy.backoff = :linear
config.adapters.telegram.retry_strategy.base_interval = 2

# WhatsApp: 4 retries with constant interval
config.adapters.whatsapp.retry_strategy.max_retries = 4
config.adapters.whatsapp.retry_strategy.backoff = :constant
config.adapters.whatsapp.retry_strategy.base_interval = 5
```

### Priority Queues

High-priority notifications are processed in a separate queue:

```ruby
# Send high-priority notification
SolidNotify.notify(
  recipient: "user@example.com",
  message: "Critical alert!",
  via: :email,
  metadata: { priority: "high" }
)
```

### Custom Adapters

Create custom adapters by inheriting from `SolidNotify::Adapters::Base`:

```ruby
module SolidNotify
  module Adapters
    class CustomAdapter < Base
      def deliver(notification)
        # Implementation
        { success: true, external_id: "123" }
      end
      
      def validate_recipient(recipient)
        # Validation logic
      end
    end
  end
end
```

## Template System Features

### Template Resolution

```ruby
# Templates are resolved in this order:
# 1. Localized version (if I18n.locale != default)
# 2. Format-specific version (.html.erb, .text.erb)
# 3. Generic version (.erb)

resolver = SolidNotify::TemplateResolver.new
resolver.resolve("email", "welcome", data, format: "html")
```

### Template Caching

Templates are cached in production for performance:

```ruby
# Precompile all templates
resolver.precompile_templates

# Clear template cache
resolver.clear_cache!
```

### Channel-Specific Loaders

```ruby
# Email loader with HTML/text support
loader = SolidNotify::EmailTemplateLoader.new
html = loader.load("welcome", data, format: "html")

# SMS loader with truncation
loader = SolidNotify::SmsTemplateLoader.new
sms = loader.load("alert", data, truncate: true)

# Telegram loader with Markdown
loader = SolidNotify::TelegramTemplateLoader.new
message = loader.load("notification", data, parse_mode: "Markdown")
```

## Monitoring & Observability

### ActiveSupport::Notifications Events

Subscribe to notification events for monitoring:

```ruby
# Subscribe to all SolidNotify events
SolidNotify::Instrumentation.subscribe_to_all do |event|
  puts "Event: #{event.name}, Duration: #{event.duration}ms"
  puts "Payload: #{event.payload}"
end

# Subscribe to specific events
ActiveSupport::Notifications.subscribe("delivered.solid_notify") do |*args|
  event = ActiveSupport::Notifications::Event.new(*args)
  Rails.logger.info "Notification delivered in #{event.duration}ms"
end
```

Available events:
- `deliver.solid_notify` - Delivery attempt
- `delivered.solid_notify` - Successful delivery
- `failure.solid_notify` - Delivery failure
- `retry.solid_notify` - Retry scheduled
- `dead_letter.solid_notify` - Sent to dead letter queue
- `circuit_breaker.solid_notify` - Circuit breaker state change
- `webhook.solid_notify` - Webhook received
- `template_render.solid_notify` - Template rendered
- `slow_delivery.solid_notify` - Slow delivery detected

### Metrics Collection

```ruby
# Access metrics instance
metrics = SolidNotify::Metrics.instance

# Get summary of all metrics
summary = metrics.summary
puts summary[:totals][:success_rate]
puts summary[:by_channel]
puts summary[:performance]

# Export metrics
metrics.export(format: :json)
metrics.export(format: :prometheus)
metrics.export(format: :csv)

# Reset metrics
metrics.reset(:notifications_sent)
metrics.reset # Reset all
```

### Structured Logging

```ruby
# Configure structured logging
SolidNotify.logger = SolidNotify::Logger.new(
  logger: Rails.logger,
  formatter: SolidNotify::Logger::StructuredFormatter.new
)

# Use specialized loggers
SolidNotify.notification_logger.log_delivery(
  notification,
  event: :success,
  duration_ms: 150
)

SolidNotify.performance_logger.log_timing(
  :delivery,
  duration_ms: 5200,
  channel: "email"
)

SolidNotify.error_logger.log_exception(
  exception,
  context: { notification_id: 123 }
)

# Log with context
SolidNotify.logger.with_context(user_id: 123) do
  SolidNotify.logger.info("Processing notification")
end
```

### Performance Monitoring

```ruby
# Track custom operations
monitor = SolidNotify::PerformanceMonitor.instance

result = monitor.track("custom_operation") do
  # Your code here
end

# Get performance report
report = monitor.report
puts report[:slowest_operations]
puts report[:throughput]
puts report[:memory]

# Find slow operations
slow_ops = monitor.slow_operations(threshold_multiplier: 1.5)
```

### Health Checks

```ruby
# Run health checks
health = SolidNotify::HealthCheck.new
summary = health.run

puts summary[:status]     # :healthy, :degraded, :unhealthy, :critical
puts summary[:checks]      # Individual check results
puts health.healthy?       # true/false

# Add custom health checks
health.register(:custom_check) do
  if some_condition_met?
    { status: :healthy, message: "Custom check passed" }
  else
    { status: :unhealthy, message: "Custom check failed" }
  end
end

# Add health check endpoint to Rails
# In config/application.rb:
config.middleware.use SolidNotify::HealthCheckMiddleware, path: "/health"
# Access at: GET /health
```

### Monitoring Configuration

```ruby
SolidNotify.configure do |config|
  # Set slow delivery threshold (ms)
  config.slow_delivery_threshold = 5000
  
  # Configure metrics
  config.metrics_enabled = true
  config.metrics_retention = 1.hour
  
  # Configure logging
  config.log_level = :info
  config.log_format = :json # or :pretty
  
  # Health check settings
  config.health_check_enabled = true
end
```

### Dashboard Example

```ruby
# Simple metrics dashboard
class SolidNotifyDashboard
  def self.render
    metrics = SolidNotify::Metrics.instance.summary
    health = SolidNotify::HealthCheck.new.run
    performance = SolidNotify::PerformanceMonitor.instance.report
    
    {
      overview: {
        health_status: health[:status],
        success_rate: metrics[:totals][:success_rate],
        total_sent: metrics[:totals][:sent],
        total_failed: metrics[:totals][:failed]
      },
      channels: metrics[:by_channel],
      performance: {
        avg_delivery_time: performance[:operations][:delivery][:avg_duration],
        slow_operations: performance[:slowest_operations].first(5)
      },
      issues: {
        open_circuit_breakers: metrics[:circuit_breakers][:current_open],
        dead_letter_count: metrics[:totals][:dead_letter],
        recent_errors: metrics[:errors][:total]
      }
    }
  end
end
```

## Development

After checking out the repo, run `bin/setup` to install dependencies. Then, run `rake spec` to run the tests.

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/yourusername/solid_notify.

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).