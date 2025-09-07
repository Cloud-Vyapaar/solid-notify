# SolidNotify

[![Gem Version](https://badge.fury.io/rb/solid_notify.svg)](https://badge.fury.io/rb/solid_notify)
[![Ruby](https://img.shields.io/badge/Ruby-%3E%3D%202.7.0-red)](https://www.ruby-lang.org)
[![Rails](https://img.shields.io/badge/Rails-%3E%3D%206.1-red)](https://rubyonrails.org)

A robust, multi-channel notification system for Rails applications. SolidNotify provides a unified interface for sending notifications through Email, SMS, Telegram, and WhatsApp with built-in retry logic, template support, and delivery tracking.

**Current Version**: 0.5.0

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

## Requirements

- Ruby >= 2.7.0
- Rails >= 6.1
- ActiveRecord, ActiveJob, ActionMailer (included with Rails)

## Installation

### Step 1: Add the gem to your Gemfile

```ruby
# Basic installation (email support only)
gem 'solid_notify', '~> 0.5.0'

# With SMS support (Twilio)
gem 'solid_notify', '~> 0.5.0'
gem 'twilio-ruby', '~> 6.0'  # Required for SMS/WhatsApp via Twilio

# With Telegram support
gem 'solid_notify', '~> 0.5.0'
gem 'telegram-bot-ruby', '~> 1.0'  # Required for Telegram

# With WhatsApp Business API support
gem 'solid_notify', '~> 0.5.0'
gem 'faraday', '~> 2.0'  # Required for generic WhatsApp Business API

# Full installation (all channels)
gem 'solid_notify', '~> 0.5.0'
gem 'twilio-ruby', '~> 6.0'
gem 'telegram-bot-ruby', '~> 1.0'
gem 'faraday', '~> 2.0'
```

### Step 2: Install dependencies

```bash
$ bundle install
```

### Step 3: Run the installation generator

```bash
$ rails generate solid_notify:install
```

This will:
- Create a migration file in `db/migrate/`
- Create an initializer at `config/initializers/solid_notify.rb`
- Mount the engine routes in `config/routes.rb`
- Display setup instructions

### Step 4: Run migrations

```bash
$ rails db:migrate
```

This creates the `solid_notifications` table with proper indexes for performance.

## Architecture

SolidNotify is a **Rails Engine** that integrates seamlessly with your Rails application:

- **Database**: Uses your app's database via ActiveRecord (adds `solid_notifications` table)
- **Jobs**: Integrates with your app's ActiveJob configuration
- **Routes**: Mounts at `/solid_notify` for webhook endpoints
- **Controllers**: Provides webhook controllers at `app/controllers/solid_notify/webhooks/`
- **Mailers**: Uses your app's ActionMailer configuration
- **Credentials**: Auto-loads from Rails credentials if configured

## Quick Start

Minimal setup to get started:

```ruby
# config/initializers/solid_notify.rb
SolidNotify.configure do |config|
  # Email only requires from_address
  config.adapters.email.from_address = "noreply@yourapp.com"
end

# Send your first notification
SolidNotify.notify(
  recipient: "user@example.com",
  message: "Welcome to our app!",
  via: :email
)
```

## Rails Integration Best Practices

### 1. User Model Integration

```ruby
# app/models/user.rb
class User < ApplicationRecord
  # Store notification preferences
  serialize :notification_preferences, Hash
  
  def notify(message, via: preferred_channel, **options)
    SolidNotify.notify(
      recipient: notification_recipient(via),
      message: message,
      via: via,
      **options
    )
  end
  
  private
  
  def notification_recipient(channel)
    case channel
    when :email then email
    when :sms then phone_number
    when :telegram then telegram_chat_id
    when :whatsapp then whatsapp_number
    end
  end
  
  def preferred_channel
    notification_preferences[:channel] || :email
  end
end
```

### 2. ActiveRecord Callbacks

```ruby
# app/models/order.rb
class Order < ApplicationRecord
  after_create :send_confirmation
  after_update :send_status_update, if: :status_changed?
  
  private
  
  def send_confirmation
    SolidNotify.notify(
      recipient: user.email,
      via: :email,
      template: "order_confirmation",
      template_data: {
        order_number: number,
        total: total,
        items: line_items.map(&:name)
      }
    )
  end
  
  def send_status_update
    SolidNotify.notify(
      recipient: user.phone_number,
      via: :sms,
      message: "Order ##{number} is now #{status}"
    )
  end
end
```

### 3. Background Job Integration

```ruby
# config/application.rb
config.active_job.queue_adapter = :sidekiq

# config/sidekiq.yml
:queues:
  - default
  - notifications
  - mailers
```

### 4. Environment-Specific Configuration

```ruby
# config/initializers/solid_notify.rb
SolidNotify.configure do |config|
  if Rails.env.production?
    # Production settings from credentials
    config.adapters.email.from_address = Rails.application.credentials.dig(:solid_notify, :email, :from_address)
  elsif Rails.env.staging?
    # Staging with test recipients
    config.test_mode = true
    config.test_recipients = ["staging@yourapp.com"]
  else
    # Development - log only
    config.delivery_method = :log
  end
end
```

### 5. Testing in Rails Apps

```ruby
# spec/rails_helper.rb
require 'solid_notify/test_helper'

RSpec.configure do |config|
  config.include SolidNotify::TestHelper, type: :model
  config.include SolidNotify::TestHelper, type: :request
  
  config.before(:each) do
    # Clear notification queue between tests
    SolidNotify::Notification.destroy_all
  end
end

# spec/models/user_spec.rb
RSpec.describe User, type: :model do
  it "sends welcome notification on creation" do
    expect {
      User.create!(email: "test@example.com")
    }.to change { SolidNotify::Notification.count }.by(1)
    
    notification = SolidNotify::Notification.last
    expect(notification.channel).to eq("email")
    expect(notification.recipient).to eq("test@example.com")
  end
end
```

## Configuration

### Method 1: Using Rails Credentials (Recommended)

First, edit your credentials:

```bash
$ rails credentials:edit
```

Add this structure to your credentials file:

```yaml
# config/credentials.yml.enc
solid_notify:
  email:
    from_address: "notifications@yourapp.com"
    smtp_settings:
      address: "smtp.gmail.com"
      port: 587
      user_name: "your_email@gmail.com"
      password: "your_app_password"
      authentication: "plain"
      enable_starttls_auto: true
  sms:
    account_sid: "YOUR_TWILIO_ACCOUNT_SID"
    auth_token: "YOUR_TWILIO_AUTH_TOKEN"
    from_number: "+15551234567"
  telegram:
    bot_token: "YOUR_TELEGRAM_BOT_TOKEN"
  whatsapp:
    api_key: "YOUR_WHATSAPP_API_KEY"
    from_number: "+15551234567"

# Alternative credential paths also work:
twilio:
  account_sid: "YOUR_TWILIO_ACCOUNT_SID"
  auth_token: "YOUR_TWILIO_AUTH_TOKEN"
  phone_number: "+15551234567"
telegram:
  bot_token: "YOUR_TELEGRAM_BOT_TOKEN"
```

The Rails Engine will automatically load these credentials on startup.

### Method 2: Using Initializer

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
    user_name: ENV["SMTP_USERNAME"],
    password: ENV["SMTP_PASSWORD"],
    authentication: "plain",
    enable_starttls_auto: true
  }
  config.adapters.email.retry_strategy.max_retries = 3
  config.adapters.email.retry_strategy.backoff = :exponential
  
  # SMS settings (Twilio) with retry strategy
  config.adapters.sms.account_sid = Rails.application.credentials.dig(:solid_notify, :sms, :account_sid)
  config.adapters.sms.auth_token = Rails.application.credentials.dig(:solid_notify, :sms, :auth_token)
  config.adapters.sms.from_number = Rails.application.credentials.dig(:solid_notify, :sms, :from_number)
  config.adapters.sms.retry_strategy.max_retries = 5
  config.adapters.sms.retry_strategy.backoff = :exponential_with_jitter
  
  # Telegram settings
  config.adapters.telegram.bot_token = Rails.application.credentials.dig(:solid_notify, :telegram, :bot_token)
  
  # WhatsApp settings
  config.adapters.whatsapp.api_key = Rails.application.credentials.dig(:solid_notify, :whatsapp, :api_key)
  config.adapters.whatsapp.from_number = Rails.application.credentials.dig(:solid_notify, :whatsapp, :from_number)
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

### Exception Types

SolidNotify provides specific error classes for different failure scenarios:

```ruby
begin
  notification = SolidNotify.notify(
    recipient: "user@example.com",
    message: "Important notification",
    via: :email
  )
  
  # Check delivery status
  if notification.delivered?
    Rails.logger.info "Notification sent successfully: #{notification.external_id}"
  end
  
rescue SolidNotify::ValidationError => e
  # Handle validation errors (invalid recipient, missing required fields)
  Rails.logger.error "Invalid notification: #{e.message}"
  # Log to error tracking service
  Rollbar.error(e, recipient: recipient)
  
rescue SolidNotify::RateLimitError => e
  # Handle rate limiting with retry
  Rails.logger.warn "Rate limited, retrying after #{e.retry_after} seconds"
  # Schedule retry
  NotificationWorker.perform_in(e.retry_after.seconds, params)
  
rescue SolidNotify::CircuitOpenError => e
  # Circuit breaker is open for this channel
  Rails.logger.error "Circuit breaker open for #{e.channel}"
  # Try alternative channel
  SolidNotify.notify(recipient: recipient, message: message, via: :sms)
  
rescue SolidNotify::TemporaryFailureError => e
  # Temporary failure, will be automatically retried by the gem
  Rails.logger.warn "Temporary failure: #{e.message}"
  # Optionally notify ops team if critical
  notify_ops_team if critical_notification?
  
rescue SolidNotify::PermanentFailureError => e
  # Permanent failure, won't be retried
  Rails.logger.error "Permanent failure: #{e.message}"
  # Mark user as unreachable
  user.update(notification_status: :unreachable)
  # Notify through alternative means
  send_fallback_notification(user)
  
rescue SolidNotify::DeliveryError => e
  # Generic delivery failure
  Rails.logger.error "Delivery failed: #{e.message}"
  # Store failure for analysis
  FailedNotification.create(
    recipient: recipient,
    error: e.message,
    channel: via
  )
end
```

### Handling Multiple Channels with Fallback

```ruby
class NotificationService
  CHANNEL_PRIORITY = [:email, :sms, :telegram, :whatsapp]
  
  def send_with_fallback(recipient, message, metadata = {})
    last_error = nil
    
    CHANNEL_PRIORITY.each do |channel|
      begin
        # Skip if channel not configured for recipient
        next unless recipient_has_channel?(recipient, channel)
        
        notification = SolidNotify.notify(
          recipient: get_recipient_for_channel(recipient, channel),
          message: message,
          via: channel,
          metadata: metadata
        )
        
        # Success - log and return
        Rails.logger.info "Sent via #{channel}: #{notification.id}"
        return notification
        
      rescue SolidNotify::CircuitOpenError => e
        Rails.logger.warn "#{channel} circuit open, trying next channel"
        last_error = e
        next
        
      rescue SolidNotify::ValidationError => e
        Rails.logger.warn "Invalid #{channel} recipient: #{e.message}"
        last_error = e
        next
        
      rescue StandardError => e
        Rails.logger.error "Failed to send via #{channel}: #{e.message}"
        last_error = e
        next
      end
    end
    
    # All channels failed
    raise last_error || SolidNotify::DeliveryError.new("All channels failed")
  end
  
  private
  
  def recipient_has_channel?(recipient, channel)
    case channel
    when :email then recipient.email.present?
    when :sms then recipient.phone.present?
    when :telegram then recipient.telegram_id.present?
    when :whatsapp then recipient.whatsapp_number.present?
    end
  end
  
  def get_recipient_for_channel(recipient, channel)
    case channel
    when :email then recipient.email
    when :sms then recipient.phone
    when :telegram then recipient.telegram_id
    when :whatsapp then recipient.whatsapp_number
    end
  end
end
```

### Retry with Exponential Backoff

```ruby
class RobustNotificationJob < ApplicationJob
  retry_on SolidNotify::TemporaryFailureError, wait: :exponentially_longer, attempts: 5
  retry_on SolidNotify::RateLimitError, wait: ->(executions) { executions ** 2 }
  
  discard_on SolidNotify::PermanentFailureError do |job, error|
    Rails.logger.error "Discarding notification: #{error.message}"
  end
  
  def perform(recipient, message, channel)
    SolidNotify.notify(
      recipient: recipient,
      message: message,
      via: channel
    )
  rescue SolidNotify::CircuitOpenError => e
    # Try alternative channel
    alternative = find_alternative_channel(channel)
    if alternative
      SolidNotify.notify(
        recipient: recipient,
        message: message,
        via: alternative
      )
    else
      raise e
    end
  end
  
  private
  
  def find_alternative_channel(failed_channel)
    alternatives = {
      email: :sms,
      sms: :email,
      telegram: :whatsapp,
      whatsapp: :telegram
    }
    alternatives[failed_channel.to_sym]
  end
end
```

### Monitoring Failed Notifications

```ruby
# Track and analyze failures
class NotificationMonitor
  def self.check_failures
    failed = SolidNotify::Notification
      .where(status: 'failed')
      .where('created_at > ?', 1.hour.ago)
      .group(:channel, :error_message)
      .count
    
    failed.each do |(channel, error), count|
      if count > 10
        # Alert ops team
        OpsMailer.high_failure_rate(channel, error, count).deliver_later
        
        # Check if circuit breaker should be opened manually
        if should_open_circuit?(channel, error, count)
          SolidNotify::CircuitBreakerManager.instance.open(channel)
        end
      end
    end
  end
  
  def self.should_open_circuit?(channel, error, count)
    # Custom logic to determine if circuit should be opened
    count > 50 || error.include?("Authentication failed")
  end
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

## Troubleshooting

### Common Issues and Solutions

#### 1. LoadError: cannot load such file -- twilio-ruby

**Problem**: Trying to use SMS/WhatsApp without the required gem.

**Solution**: Add the required gem to your Gemfile:
```ruby
gem 'twilio-ruby', '~> 6.0'
```

#### 2. Notifications not being sent

**Problem**: Notifications are created but not delivered.

**Solution**: Check that your background job processor is running:
```bash
# For Sidekiq
bundle exec sidekiq -q notifications

# For Delayed Job
rails jobs:work

# Check job queue depth
rails console
> ActiveJob::Base.queue_adapter.enqueued_jobs.count
```

#### 3. Circuit breaker is open

**Problem**: Getting `SolidNotify::CircuitOpenError` exceptions.

**Solution**: The circuit breaker has opened due to repeated failures. Check and fix the underlying issue, then reset:
```ruby
# Check circuit breaker status
SolidNotify::CircuitBreakerManager.instance.status

# Reset a specific channel
SolidNotify::CircuitBreakerManager.instance.reset("email")

# Reset all circuit breakers
SolidNotify::CircuitBreakerManager.instance.reset_all
```

#### 4. Credentials not loading

**Problem**: Getting nil values for credentials even though they're set.

**Solution**: Ensure credentials are properly encrypted and accessible:
```bash
# Check if credentials are accessible
rails console
> Rails.application.credentials.solid_notify
# Should return your configuration, not nil

# If nil, re-edit credentials with proper master key
EDITOR=vim rails credentials:edit
```

#### 5. Webhook signature verification failing

**Problem**: Webhooks are rejected with 401 Unauthorized.

**Solution**: 
1. Check webhook URLs are correctly configured with your provider
2. Ensure signature verification settings match:
```ruby
# In initializer
config.webhook_security.verify_signature = true  # or false to disable
```

#### 6. Migration fails with duplicate index

**Problem**: Migration fails saying index already exists.

**Solution**: You may have run the generator multiple times. Check existing migrations:
```bash
# Check for duplicate migrations
ls db/migrate/*solid_notifications*

# If duplicates exist, remove the newer one
rm db/migrate/[newer_timestamp]_create_solid_notifications.rb

# Rollback if needed
rails db:rollback STEP=1
```

#### 7. Templates not found

**Problem**: Getting template not found errors.

**Solution**: Ensure templates are in the correct location:
```bash
# Generate a template
rails generate solid_notify:template email welcome

# Check template location
ls app/views/solid_notify/email/welcome.*
```

#### 8. Rate limiting errors

**Problem**: Getting `SolidNotify::RateLimitError`.

**Solution**: You're hitting rate limits. Options:
1. Reduce sending rate
2. Adjust rate limits in config:
```ruby
config.rate_limits.per_recipient = 100  # per day
config.rate_limits.per_hour = 1000
```
3. Implement exponential backoff in your application

### Debugging Tips

#### Enable verbose logging
```ruby
# In initializer
SolidNotify.configure do |config|
  config.log_level = :debug
end

# Or in Rails console
SolidNotify.configuration.log_level = :debug
```

#### Check notification status
```ruby
# Find recent notifications
notifications = SolidNotify::Notification.order(created_at: :desc).limit(10)

# Check specific notification
notification = SolidNotify::Notification.find(123)
puts notification.status
puts notification.error_message
puts notification.delivery_metadata
```

#### Test adapters directly
```ruby
# Test email adapter
adapter = SolidNotify::Adapters::EmailAdapter.new
result = adapter.deliver(notification)

# Check adapter configuration
SolidNotify.configuration.adapters.email.inspect
```

#### Monitor job queues
```ruby
# Check pending jobs
ActiveJob::Base.queue_adapter.enqueued_jobs

# Check failed jobs (depends on your job backend)
# For Sidekiq:
require 'sidekiq/api'
Sidekiq::RetrySet.new.size
Sidekiq::DeadSet.new.size
```

### Getting Help

If you encounter issues not covered here:

1. Check the [GitHub Issues](https://github.com/ritvik/solid-notify/issues)
2. Enable debug logging and check logs
3. Create a minimal reproduction case
4. Open a new issue with details

## Development

### Running Tests

Using Docker (recommended):
```bash
# Build test container
docker build -t solid-notify-test .

# Run all tests
docker run --rm solid-notify-test

# Run specific tests
docker run --rm solid-notify-test bundle exec rspec spec/solid_notify/notification_spec.rb
```

Without Docker:
```bash
# Install dependencies
bundle install

# Setup test database
cd spec/dummy
rails db:create db:migrate RAILS_ENV=test
cd ../..

# Run tests
bundle exec rspec
```

### Development Setup

After checking out the repo:
```bash
# Install dependencies
bin/setup

# Run tests
rake spec

# Run linter
bundle exec rubocop

# Build gem locally
gem build solid_notify.gemspec

# Install locally for testing
gem install ./solid_notify-0.5.0.gem
```

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/ritvik/solid-notify.

### Contributing Guidelines

1. Fork the repository
2. Create your feature branch (`git checkout -b feature/my-new-feature`)
3. Write tests for your changes
4. Ensure all tests pass (`bundle exec rspec`)
5. Check code style (`bundle exec rubocop`)
6. Commit your changes (`git commit -am 'Add new feature'`)
7. Push to the branch (`git push origin feature/my-new-feature`)
8. Create a Pull Request

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).