# frozen_string_literal: true

SolidNotify.configure do |config|
  # Basic Configuration
  config.max_retries = 5
  config.retry_delays = [0, 3, 30, 300, 1800] # seconds
  config.queue_name = "notifications"
  config.retention_period = 90.days

  # Rate Limiting
  config.rate_limits.per_recipient = 100 # per day
  config.rate_limits.per_hour = 1000

  # Template Paths
  config.template_paths = ["app/views/solid_notify"]

  # Email Configuration
  config.adapters.email.delivery_method = :smtp
  config.adapters.email.from_address = "notifications@example.com"
  # config.adapters.email.smtp_settings = {
  #   address: "smtp.gmail.com",
  #   port: 587,
  #   domain: "example.com",
  #   user_name: "your_email@gmail.com",
  #   password: "your_password",
  #   authentication: "plain",
  #   enable_starttls_auto: true
  # }

  # SMS Configuration (Twilio)
  # config.adapters.sms.provider = :twilio
  # config.adapters.sms.account_sid = Rails.application.credentials.dig(:twilio, :account_sid)
  # config.adapters.sms.auth_token = Rails.application.credentials.dig(:twilio, :auth_token)
  # config.adapters.sms.from_number = Rails.application.credentials.dig(:twilio, :phone_number)
  # config.adapters.sms.status_callback_url = "https://your-app.com/solid_notify/webhooks/twilio"

  # Telegram Configuration
  # config.adapters.telegram.bot_token = Rails.application.credentials.dig(:telegram, :bot_token)
  # config.adapters.telegram.parse_mode = "Markdown" # or "HTML"
  # config.adapters.telegram.disable_notification = false

  # WhatsApp Configuration (Twilio)
  # config.adapters.whatsapp.provider = :twilio
  # config.adapters.whatsapp.api_key = Rails.application.credentials.dig(:whatsapp, :api_key)
  # config.adapters.whatsapp.from_number = Rails.application.credentials.dig(:whatsapp, :phone_number)
  # config.adapters.whatsapp.webhook_url = "https://your-app.com/solid_notify/webhooks/whatsapp"

  # Webhook Security
  config.webhook_security.verify_signature = true
  # config.webhook_security.allowed_ips = ["192.168.1.1", "10.0.0.0/8"]
end