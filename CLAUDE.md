# SolidNotify - Ruby Gem Project

## Project Type
This is a **Ruby Gem**, not a Rails application. It provides notification functionality that can be integrated into Rails applications.

## Architecture
- **Type**: Ruby Gem
- **Framework Integration**: Rails Engine (provides controllers, jobs, models)
- **Dependencies**: ActiveRecord, ActiveJob, ActionMailer
- **Installation**: Added to host Rails applications via Gemfile

## Key Components

### Gem Structure
- `lib/solid_notify.rb` - Main gem entry point
- `lib/solid_notify/` - Core gem functionality
- `solid_notify.gemspec` - Gem specification
- `lib/generators/` - Rails generators for installation

### Core Features
- **Multi-channel notifications**: Email, SMS, Telegram, WhatsApp
- **Job processing**: ActiveJob integration for async delivery
- **Circuit breaker**: Resilience pattern for failed notifications
- **Template system**: ERB templates with security features
- **Admin interface**: Rails engine controllers and views

### Database Integration
- Provides migration templates (`lib/generators/solid_notify/templates/create_solid_notifications.rb`)
- Host Rails apps run migrations during installation
- Uses ActiveRecord models that extend the host app's database

### Testing
- RSpec test suite in `spec/` directory
- Test database setup via `spec/rails_helper.rb`
- Docker-based testing environment
- Mock Rails environment for gem testing

## Development Commands

### Testing
```bash
# Run all tests
docker run --rm solid-notify-test

# Run specific tests
docker run --rm solid-notify-test bundle exec rspec spec/path/to/test_spec.rb

# Build test container
docker build -t solid-notify-test .
```

### Gem Development
```bash
# Build gem
gem build solid_notify.gemspec

# Install locally
gem install solid_notify-*.gem

# Run gem specs
bundle exec rspec
```

## Recent Fixes Applied
1. **File structure**: Moved job files to correct `lib/solid_notify/jobs/` location
2. **SMS adapter**: Fixed timeout import and error handling
3. **Circuit breaker**: Fixed state transition logic in tests
4. **Template resolver**: Fixed path handling, XSS prevention, caching, and localization
5. **Test coverage**: Improved from 48% to 50%

## Known Issues
- Some database schema issues in test environment (delivered_at column)
- Job integration tests need database schema alignment
- Custom retry logic tests have timing dependencies

## Integration Notes
When installed in a Rails app, this gem:
- Adds notification models and jobs to the host app
- Provides generators to install migrations and templates
- Integrates with the host app's ActiveRecord and ActiveJob setup
- Can be configured via Rails initializers