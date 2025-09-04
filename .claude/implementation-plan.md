# Implementation Plan: solid-notify Rails Plugin

## **IMPORTANT REQUIREMENTS**
- **ALL COMMANDS MUST BE RUN USING DOCKER** - No direct local gem generation or Rails commands
- **LOAD RAILS 8 CONTEXT** from Context7 MCP before starting implementation
- **MAINTAIN DETAILED CHANGELOG** in `.claude/changelog.md` tracking all implementation progress
- **USE TEST-DRIVEN DEVELOPMENT (TDD)** - Write tests first, then implementation for every feature

## **Phase 1: Core Gem Structure** (1-2 days)
1. **Create Ruby gem skeleton**
   - Generate gem structure with bundler
   - Setup gemspec with Rails 8.0+ dependency
   - Configure RSpec for testing
   - Setup CI/CD workflow

2. **Rails Integration Foundation**
   - Create Rails engine/railtie for auto-loading
   - Setup generator for installation (`rails g solid_notify:install`)
   - Create migration template for solid_notifications table
   - Create initializer template with default configuration

3. **Core Models & Database**
   - `SolidNotify::Notification` ActiveRecord model
   - Database indexes for performance (recipient, status, channel)
   - Model validations and associations

## **Phase 2: Configuration System** (1 day)
1. **Configuration DSL**
   - `SolidNotify::Configuration` class with nested adapter configs
   - `SolidNotify.configure` block interface
   - Default configuration values
   - Credential validation on startup

2. **Adapter Registry**
   - Base `SolidNotify::Adapter` abstract class
   - Adapter registration and lookup system
   - Channel validation logic

## **Phase 3: Job System & Core Logic** (2-3 days)
1. **Active Job Integration**
   - `SolidNotify::DeliveryJob` with retry configuration
   - Job serialization for notification parameters
   - Dead letter queue handling after max retries

2. **Main Interface**
   - `SolidNotify.notify` public API method
   - `SolidNotify.notify_later` for delayed delivery
   - Parameter validation and preprocessing
   - Multi-channel job enqueueing logic

3. **Template System**
   - Template resolution by channel and template name
   - ERB rendering with data context
   - Fallback to plain message when template missing

## **Phase 4: Email Adapter** (1-2 days)
1. **Action Mailer Integration**
   - `SolidNotify::EmailAdapter` class
   - Mailer class generation for consistent patterns
   - HTML/text template support
   - Error handling for invalid emails

## **Phase 5: SMS Adapter** (1-2 days)
1. **Twilio Integration**
   - `SolidNotify::SmsAdapter` class
   - Twilio client configuration
   - Phone number validation
   - SMS delivery and error handling

## **Phase 6: Telegram Adapter** (2 days)
1. **Bot API Integration**
   - `SolidNotify::TelegramAdapter` class
   - Bot token validation
   - Chat ID handling
   - Message formatting and delivery

## **Phase 7: WhatsApp Adapter** (1-2 days)
1. **Twilio WhatsApp Business API**
   - `SolidNotify::WhatsappAdapter` class
   - Template message support
   - WhatsApp-specific formatting rules

## **Phase 8: Testing & Documentation** (2-3 days)
1. **Comprehensive Test Suite**
   - Unit tests for all adapters
   - Integration tests with dummy Rails app
   - Job testing with test helpers
   - Error scenario coverage

2. **Documentation**
   - README with quick start guide
   - API documentation
   - Configuration examples
   - Troubleshooting guide

## **Technical Files to Create:**

### **Core Structure:**
```
lib/
├── solid_notify.rb                    # Main entry point and public API
├── solid_notify/
│   ├── engine.rb                      # Rails integration
│   ├── configuration.rb               # Configuration DSL
│   ├── notification.rb                # ActiveRecord model
│   ├── delivery_job.rb                # Active Job class
│   ├── template_resolver.rb           # Template finding and rendering
│   └── adapters/
│       ├── base_adapter.rb            # Abstract adapter base class
│       ├── email_adapter.rb           # Action Mailer integration
│       ├── sms_adapter.rb             # Twilio SMS
│       ├── telegram_adapter.rb        # Telegram Bot API
│       └── whatsapp_adapter.rb        # Twilio WhatsApp
```

### **Generators:**
```
lib/generators/solid_notify/
├── install_generator.rb
└── templates/
    ├── migration.rb.tt
    └── initializer.rb.tt
```

### **Root Files:**
```
solid-notify.gemspec
Gemfile
Rakefile
README.md
.gitignore
.rspec
spec/spec_helper.rb
spec/rails_helper.rb
```

## **Detailed Implementation Steps:**

### **Phase 1.1: Gem Skeleton (TDD)**
1. **Load Rails 8 context from Context7 MCP** for latest API patterns
2. **Run via Docker**: `docker run --rm -v $(pwd):/workspace -w /workspace ruby:3.3 bundle gem solid-notify --no-mit --no-coc`
3. **Setup RSpec first** with Rails testing helpers via Docker
4. **Write initial integration test** for `SolidNotify.notify` API
5. Update gemspec with:
   - Rails 8.0+ dependency (using latest stable version from context)
   - solid_queue dependency
   - twilio-ruby dependency
   - telegram-bot-ruby dependency
6. Create basic directory structure

### **Phase 1.2: Rails Engine Setup (TDD)**
1. **Write tests** for Rails engine integration and auto-loading
2. **Write tests** for generator functionality
3. Create `lib/solid_notify/engine.rb` with:
   - Engine class inheriting from Rails::Engine
   - Auto-loading configuration
   - Generator path registration
4. Update main `lib/solid_notify.rb` with module structure

### **Phase 1.3: Database Foundation (TDD)**
1. **Write tests** for migration and model functionality
2. **Write tests** for database queries and performance
3. Create migration template for solid_notifications table
4. Add proper indexes for query performance
5. Create ActiveRecord model with validations
6. Setup associations and scopes

### **Phase 1.4: Installation Generator (TDD)**
1. **Write tests** for generator behavior and file creation
2. **Write tests** for initializer configuration
3. Create `install_generator.rb` that:
   - Copies migration file
   - Creates initializer with default config
   - Provides setup instructions
4. Run tests to verify generator functionality

## **Key Design Decisions:**

### **Error Handling Strategy**
- Each notification attempt creates a database record
- Failed attempts update retry_count and error_message
- After max retries, status becomes 'dead'
- No cross-channel fallbacks to keep adapters isolated

### **Template Resolution**
```
app/views/solid_notify/
├── email/
│   ├── order_ready.html.erb
│   └── order_ready.text.erb
├── sms/
│   └── order_ready.text.erb
└── telegram/
    └── order_ready.text.erb
```

### **Job Structure**
- Single `DeliveryJob` handles all channels
- Job arguments: notification_id, channel, attempt_number
- Retry logic handled by Active Job with custom delays
- Database record updated on each attempt

### **Configuration Pattern**
- Nested configuration objects per adapter
- Lazy credential loading from Rails credentials
- Validation on first use, not at startup
- Environment-specific overrides supported

**Estimated Timeline: 10-14 days total**

Ready to proceed with gem skeleton creation?