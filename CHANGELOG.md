# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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

[Unreleased]: https://github.com/yourusername/solid_notify/compare/v0.2.0...HEAD
[0.2.0]: https://github.com/yourusername/solid_notify/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/yourusername/solid_notify/releases/tag/v0.1.0