# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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

[Unreleased]: https://github.com/yourusername/solid_notify/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/yourusername/solid_notify/releases/tag/v0.1.0