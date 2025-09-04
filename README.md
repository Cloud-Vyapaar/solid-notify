# SolidNotify

A robust, multi-channel notification system for Rails applications. SolidNotify provides a unified interface for sending notifications through Email, SMS, Telegram, and WhatsApp with built-in retry logic, template support, and delivery tracking.

## Features

- 📨 **Multi-channel Support**: Email, SMS, Telegram, WhatsApp
- 🔄 **Automatic Retry Logic**: Exponential backoff with configurable retry limits
- 📝 **Template System**: ERB-based templates with data binding
- 📊 **Delivery Tracking**: Complete notification history and status tracking
- 🔒 **Security**: Webhook signature verification, rate limiting
- ⚡ **Performance**: Background job processing with Active Job
- 🎯 **Idempotency**: Prevent duplicate notifications
- 📈 **Monitoring**: ActiveSupport instrumentation and structured logging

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
  
  # Email settings
  config.adapters.email.from_address = "notifications@example.com"
  config.adapters.email.smtp_settings = {
    address: "smtp.gmail.com",
    port: 587,
    # ... other SMTP settings
  }
  
  # SMS settings (Twilio)
  config.adapters.sms.account_sid = Rails.application.credentials.twilio[:account_sid]
  config.adapters.sms.auth_token = Rails.application.credentials.twilio[:auth_token]
  config.adapters.sms.from_number = "+1234567890"
  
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
```

### Using Templates

Create a template in `app/views/solid_notify/email/welcome.erb`:

```erb
<h1>Welcome <%= name %>!</h1>
<p>Thank you for signing up. Your account is now active.</p>
```

Send notification with template:

```ruby
SolidNotify.notify(
  recipient: "user@example.com",
  via: :email,
  template: "welcome",
  template_data: { name: "John Doe" }
)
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

## Monitoring

### ActiveSupport Notifications

Subscribe to notification events:

```ruby
ActiveSupport::Notifications.subscribe("deliver.solid_notify") do |*args|
  event = ActiveSupport::Notifications::Event.new(*args)
  Rails.logger.info "Notification delivered in #{event.duration}ms"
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
end
```

## Webhook Endpoints

Mount the engine in `config/routes.rb`:

```ruby
mount SolidNotify::Engine => "/solid_notify"
```

This provides webhook endpoints for delivery status callbacks:
- `/solid_notify/webhooks/twilio` - Twilio SMS/WhatsApp callbacks
- `/solid_notify/webhooks/telegram` - Telegram updates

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
config.circuit_breaker.enabled = true
config.circuit_breaker.failure_threshold = 5
config.circuit_breaker.timeout = 60.seconds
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

## Development

After checking out the repo, run `bin/setup` to install dependencies. Then, run `rake spec` to run the tests.

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/yourusername/solid_notify.

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).