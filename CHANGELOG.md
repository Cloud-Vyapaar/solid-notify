# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.5.0] - 2024-01-XX  

### Added - Phase 5: Monitoring & Observability

#### Comprehensive Instrumentation
- Full ActiveSupport::Notifications integration
- 15+ instrumentation events for all key operations
- Event subscription helpers and convenience methods
- LogSubscriber for automatic Rails logging
- Custom event payloads with metadata

#### Metrics Collection System  
- Real-time metrics tracking for all operations
- Counter, gauge, and timing metric types
- Tag-based metric organization
- Metric aggregation and summarization
- Export formats: JSON, Prometheus, CSV
- Configurable metric retention
- Memory-efficient storage with automatic cleanup

#### Structured Logging
- JSON-formatted structured logging
- Pretty formatting for development
- Contextual logging with metadata
- Specialized loggers:
  - NotificationLogger for delivery events
  - PerformanceLogger for timing data
  - ErrorLogger with exception tracking
- Request ID and thread tracking
- Log level management and silencing

#### Performance Monitoring
- Operation tracking with timing
- Memory usage monitoring
- Slow operation detection
- Stage-based timing for complex operations
- Throughput calculations
- Performance thresholds and alerts
- Historical performance data

#### Health Check System
- Comprehensive health checks:
  - Database connectivity
  - Cache availability
  - Queue depths
  - Circuit breaker states
  - External service connectivity
  - Disk space
  - Memory usage
  - Recent failure rates
- Custom health check registration
- Health status levels: healthy, degraded, unhealthy, critical
- Rack middleware for health endpoints
- JSON health status responses

#### Monitoring Features
- Real-time dashboard data
- Success rate calculations
- Channel-specific metrics
- Error rate tracking
- Circuit breaker monitoring
- Queue depth monitoring
- Resource usage tracking

### Enhanced
- Delivery jobs now include performance tracking
- Templates include rendering performance metrics
- Webhooks include processing time tracking
- All adapters report detailed metrics

## [0.4.0] - 2024-01-XX

### Added - Phase 4: Advanced Template System

#### Template Resolver
- Comprehensive template resolution system with multiple search paths
- Support for localized templates (I18n integration)
- Format-specific template selection (HTML, text, Markdown)
- Smart fallback mechanism for missing templates
- Template compilation and caching for performance
- ERB template rendering with full Rails helper support

#### Template Loaders
- **EmailTemplateLoader**: HTML/text format support with CSS inlining capability
- **SmsTemplateLoader**: Message truncation and HTML stripping
- **TelegramTemplateLoader**: Markdown/HTML conversion and escaping
- **WhatsappTemplateLoader**: Approved template formatting and parameter substitution
- Channel-specific default content generation
- Format-specific processing and optimization

#### Template Caching System
- In-memory template cache for development
- Persistent cache using Rails.cache for production
- Template precompilation for deployment
- Cache invalidation and clearing mechanisms
- Configurable TTL for cached templates
- Automatic cache warming on startup

#### Security Features
- Automatic HTML escaping for user input (XSS prevention)
- Content Security Policy (CSP) headers for email templates
- Script tag sanitization and removal
- JavaScript URL blocking
- Event handler attribute sanitization
- Safe template context with restricted access

#### Template Generator
- Rails generator for creating templates: `rails g solid_notify:template`
- Support for all channels (email, SMS, Telegram, WhatsApp)
- Format-specific template generation
- Localized template creation
- Automatic preview file generation for emails
- Usage instructions after generation

#### Template Preview System
- Live template preview with sample data
- Web-based preview server for all templates
- Format switching (HTML/text/Markdown)
- Rails mailer preview integration
- Preview banner for development mode
- Sample data customization

#### Template Helpers
- Full ActionView helper integration
- Currency formatting helpers
- Date/time formatting with I18n support
- Translation helpers (t, l)
- URL helpers for links
- Partial rendering support
- Custom helper methods in template context

### Enhanced Features
- Multi-format template support per channel
- Locale-aware template resolution
- Template inheritance and partials
- Development-friendly error messages
- Production-safe error handling
- Comprehensive template testing utilities

## [0.3.0] - 2024-01-XX

### Added - Phase 3: Channel Adapters

#### Email Adapter (Action Mailer Integration)
- Full Action Mailer integration for seamless email delivery
- Support for HTML and plain text templates
- Automatic format detection and rendering
- Attachment support with metadata
- Custom subject lines via metadata
- SMTP configuration with multiple delivery methods
- Email validation with format checking
- Rate limiting support
- Comprehensive error handling for SMTP failures

#### SMS Adapter (Twilio)
- Complete Twilio API integration
- E.164 phone number validation and normalization
- Automatic message segmentation for long texts (>160 chars)
- Multi-part SMS delivery with segment tracking
- Delivery status webhook support
- Rate limiting (configurable, default 1/second)
- Comprehensive error handling:
  - Authentication errors
  - Invalid phone numbers
  - Rate limit handling
  - Server errors with retry support

#### Telegram Adapter
- Full Telegram Bot API integration
- Support for multiple recipient formats (chat ID, username)
- Rich message formatting (Markdown, HTML, MarkdownV2)
- Media support:
  - Photo messages with captions
  - Document sending
  - File attachments
- Long message handling with automatic splitting
- Configurable notification settings
- Rate limiting (30 messages/second)
- Comprehensive error handling and retry logic

#### WhatsApp Adapter
- Dual provider support:
  - Twilio WhatsApp integration
  - Generic WhatsApp Business API
- Template message support for notification templates
- Media message handling (images, documents, video, audio)
- Session management (24-hour window awareness)
- Automatic media type detection
- Template parameter substitution
- Rate limiting (configurable, default 10/second)
- Comprehensive error handling:
  - Session timeout handling
  - Template validation
  - Media URL validation

#### Webhook Controllers
- **Twilio Webhook Controller**
  - Status callback processing
  - Signature verification for security
  - Message status updates (delivered, failed, queued)
  - External ID tracking
  - Error code handling
  
- **Telegram Webhook Controller**
  - Update processing for bot interactions
  - Message handling
  - Callback query support
  - Chat ID storage for user mapping
  - Secret token verification
  - Automatic callback acknowledgment

### Enhanced Features
- Adapter-specific configuration in main config
- Per-channel rate limiting
- Template rendering with ERB support
- Comprehensive logging and instrumentation
- Provider-specific error handling
- Webhook security with IP whitelisting
- Signature verification for webhooks

### Testing
- Complete test coverage for all adapters
- WebMock integration for API testing
- Adapter-specific test helpers
- Mock responses for all providers

## [0.2.0] - 2024-01-XX

### Added - Phase 2: Job Processing & Retry Logic
- **Enhanced Notification Delivery Job**
  - Exponential backoff with jitter for better retry distribution
  - Priority queue routing for high-priority notifications
  - Automatic queue selection based on notification priority
  - Custom wait time calculation for retries
  - Comprehensive delivery result handling

- **Per-Channel Retry Strategies**
  - Configurable retry strategies per notification channel
  - Support for multiple backoff algorithms:
    - Exponential backoff
    - Exponential backoff with jitter
    - Linear backoff
    - Constant interval
  - Customizable retry parameters (max_retries, base_interval, multiplier)
  - Randomization factor for jitter implementation

- **Circuit Breaker Pattern**
  - Automatic circuit breaking for failing providers
  - Three states: closed, open, half-open
  - Configurable failure threshold and timeout
  - Circuit breaker manager for centralized control
  - Automatic state transitions based on success/failure patterns
  - ActiveSupport instrumentation for circuit breaker events
  - Distributed circuit breaker state via Rails cache

- **Dead Letter Queue**
  - Automatic dead letter queue for failed notifications
  - Configurable dead letter threshold
  - Dead letter job for processing failed notifications
  - Admin notification support for dead letter events
  - Structured logging for dead letter notifications
  - Manual intervention tracking
  - Dead letter recovery mechanisms

- **Advanced Error Handling**
  - New error types for better error categorization:
    - `CircuitOpenError` for circuit breaker failures
    - `PermanentFailureError` for non-retryable errors
    - `TemporaryFailureError` for retryable errors
    - Enhanced `RateLimitError` with retry_after support
    - `DeadLetterError` for dead letter queue operations
  - Rate limit handling with automatic rescheduling
  - Temporary failure tracking and recovery

- **Comprehensive Testing**
  - Full test coverage for notification delivery job
  - Circuit breaker unit tests
  - Dead letter job tests
  - Configuration and retry strategy tests
  - Priority queue routing tests
  - Integration tests for job processing

### Changed
- Updated configuration structure to support new features
- Enhanced notification delivery job with more sophisticated retry logic
- Improved error handling and recovery mechanisms
- Better instrumentation and monitoring capabilities

### Infrastructure
- Added dependency on `concurrent-ruby` for thread-safe operations
- Added dependency on `monitor` for synchronization
- Enhanced ActiveJob integration with custom retry strategies
- Improved Rails cache integration for distributed state

## [0.1.0] - 2024-01-XX

### Added
- Initial release of SolidNotify gem
- Multi-channel notification support (Email, SMS, Telegram, WhatsApp)
- Core notification system with Active Record integration
- Flexible configuration DSL for all channels
- Rails Engine for seamless Rails integration
- Base adapter pattern for extensibility
- Automatic retry logic with exponential backoff
- Delivery tracking and status management
- Idempotency support to prevent duplicate notifications
- Template system with ERB support
- Batch notification support
- Scheduled notifications
- Rate limiting capabilities
- Webhook endpoints for delivery callbacks
- Comprehensive error handling
- ActiveSupport instrumentation for monitoring
- Structured logging for debugging
- Validation utilities for recipients
- Installation generator for easy setup
- Database migration with proper indexes
- Security features including webhook signature verification
- IP whitelisting for webhooks
- Recipient masking in logs for privacy
- Test helpers for RSpec integration

### Infrastructure
- Complete gem structure following Ruby conventions
- Dependency management for Rails 6.1+
- RSpec test framework setup
- RuboCop linting configuration
- Development dependencies (Pry, SimpleCov, WebMock, VCR)
- Comprehensive README with usage examples
- MIT License

### Security
- Webhook signature verification support
- IP whitelisting for webhook endpoints
- Secure credential management via Rails credentials
- Input sanitization for all channels
- Rate limiting to prevent abuse

### Performance
- Background job processing with Active Job
- Optimized database indexes
- Connection pooling support
- Circuit breaker pattern ready
- Memory-efficient rate limiting

[Unreleased]: https://github.com/yourusername/solid_notify/compare/v0.5.0...HEAD
[0.5.0]: https://github.com/yourusername/solid_notify/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/yourusername/solid_notify/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/yourusername/solid_notify/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/yourusername/solid_notify/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/yourusername/solid_notify/releases/tag/v0.1.0