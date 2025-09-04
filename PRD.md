# Product Requirements Document: solid-notify

## **Overview**
A Rails plugin for unified notification delivery across multiple channels (email, SMS, Telegram, WhatsApp) backed by Active Jobs + Solid Queue, designed for simplicity and reliability.

## **Core Requirements**

### **Technical Architecture**
- **Framework**: Standalone gem for Rails 8.0+
- **Queue Backend**: Direct Solid Queue integration
- **Database**: Uses host application's existing database (PostgreSQL/MySQL/SQLite)
- **Jobs**: Async processing via Active Job + Solid Queue

### **API Design**
```ruby
# Primary Interface
SolidNotify.notify(
  recipient: "user@example.com" | "+1234567890" | telegram_chat_id,
  message: "Your order is ready!",
  via: [:email, :sms, :telegram, :whatsapp],
  template: :order_ready,           # optional
  data: { order_id: 123 }          # optional template variables
)

# Delayed delivery
SolidNotify.notify_later(wait: 1.hour, recipient: ..., message: ...)
```

### **Channel Adapters**
- **Email**: Extends Action Mailer patterns, reuses existing mailer infrastructure
- **SMS**: Twilio integration
- **Telegram**: Bot API for individual messaging
- **WhatsApp**: Twilio Business API
- **Architecture**: Fixed adapters (not pluggable initially)

### **Database Schema**
```ruby
# notifications table for audit trail
create_table :solid_notifications do |t|
  t.string :recipient, null: false
  t.string :channel, null: false        # email, sms, telegram, whatsapp
  t.text :message
  t.string :template                    # optional
  t.json :template_data                 # optional
  t.string :status                      # pending, sent, failed, dead
  t.text :error_message                 # for failures
  t.integer :retry_count, default: 0
  t.string :external_id                 # provider message ID
  t.timestamps
end
```

### **Error Handling & Reliability**
- **Retry Policy**: Exponential backoff (5 attempts: immediate, 3s, 30s, 5m, 30m)
- **Dead Letter Queue**: Failed notifications after max retries
- **Isolation**: No cross-channel fallbacks
- **Async Processing**: All delivery attempts asynchronous
- **Invalid Recipients**: Log error, mark as failed, continue processing

### **Configuration**
```ruby
# config/initializers/solid_notify.rb
SolidNotify.configure do |config|
  config.adapters.email.default_from = "noreply@app.com"
  
  config.adapters.sms.twilio_sid = Rails.application.credentials.twilio.sid
  config.adapters.sms.twilio_token = Rails.application.credentials.twilio.token
  config.adapters.sms.from_number = "+1234567890"
  
  config.adapters.telegram.bot_token = Rails.application.credentials.telegram.bot_token
  
  config.adapters.whatsapp.twilio_sid = Rails.application.credentials.twilio.sid
  config.adapters.whatsapp.twilio_token = Rails.application.credentials.twilio.token
  config.adapters.whatsapp.from_number = "whatsapp:+1234567890"
  
  config.max_retries = 5
  config.retry_delays = [0, 3, 30, 300, 1800] # seconds
end
```

### **Template System**
- **Location**: `app/views/solid_notify/[channel]/template_name.erb`
- **Fallback**: Plain message if no template
- **Variables**: Accessible via `@data` in templates
- **Example**: `app/views/solid_notify/email/order_ready.html.erb`

### **Observability**
- **Logging**: Structured logs for delivery attempts, failures
- **Metrics**: Delivery counts, failure rates per channel (Rails.logger)
- **Audit Trail**: Complete notification history in database

### **Installation & Setup**
```ruby
# Gemfile
gem 'solid_notify'

# Generate migration and initializer
rails generate solid_notify:install

# Run migration
rails db:migrate
```

## **Success Metrics**
- Zero-config setup after installation
- < 2 lines of code to send notifications
- Reliable delivery with comprehensive retry mechanism
- Complete audit trail for compliance

## **Technical Constraints**
- **Volume**: Optimized for hundreds of notifications/day
- **Latency**: Best effort delivery, no SLA requirements
- **Dependencies**: Minimal external dependencies beyond Twilio
- **Security**: Credentials via Rails credentials system

## **Implementation Phases**

### **Phase 1: Core Framework**
- Gem structure and Rails integration
- Database migration and models
- Basic notification job with retry logic
- Configuration system

### **Phase 2: Email Adapter**
- Action Mailer integration
- Template rendering
- Error handling and logging

### **Phase 3: SMS Adapter**
- Twilio SMS integration
- Phone number validation
- Delivery status tracking

### **Phase 4: Telegram Adapter**
- Bot API integration
- Chat ID management
- Message formatting

### **Phase 5: WhatsApp Adapter**
- Twilio WhatsApp Business API
- Message templates support
- Delivery confirmations

### **Phase 6: Polish**
- Comprehensive testing
- Documentation
- Error scenarios handling
- Performance optimization

## **Dependencies**
- Rails 8.0+
- Solid Queue
- Active Job
- Twilio Ruby gem
- Telegram Bot API gem

## **Open Questions for Implementation**
1. Should templates support both HTML and plain text for email?
2. How should we handle Telegram bot setup and chat ID discovery?
3. What's the preferred error notification mechanism for developers?
4. Should there be a web UI for viewing notification history?
5. How should we handle message size limits per channel?