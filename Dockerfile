FROM ruby:3.2-alpine

RUN apk add --no-cache \
    build-base \
    sqlite-dev \
    yaml-dev \
    git \
    bash

WORKDIR /app

# Copy gemspec and Gemfile first for better caching
COPY solid_notify.gemspec Gemfile Gemfile.lock* ./
COPY lib/solid_notify/version.rb ./lib/solid_notify/

# Install dependencies
RUN bundle install

# Copy the rest of the app
COPY . .

# Create test database directory
RUN mkdir -p tmp

# Default command
CMD ["bundle", "exec", "rspec"]