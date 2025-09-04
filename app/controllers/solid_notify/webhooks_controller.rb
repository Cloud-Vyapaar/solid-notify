# frozen_string_literal: true

module SolidNotify
  class WebhooksController < ActionController::Base
    skip_before_action :verify_authenticity_token
    before_action :verify_webhook_signature, if: :signature_verification_enabled?
    before_action :verify_ip_whitelist, if: :ip_whitelisting_enabled?

    protected

    def signature_verification_enabled?
      SolidNotify.configuration.webhook_security.verify_signature
    end

    def ip_whitelisting_enabled?
      SolidNotify.configuration.webhook_security.allowed_ips.present?
    end

    def verify_webhook_signature
      # Override in subclasses for provider-specific verification
      true
    end

    def verify_ip_whitelist
      allowed_ips = SolidNotify.configuration.webhook_security.allowed_ips
      
      unless allowed_ips.any? { |ip| ip_in_range?(request.remote_ip, ip) }
        render json: { error: "Unauthorized" }, status: :unauthorized
      end
    end

    def ip_in_range?(ip, range)
      if range.include?("/")
        IPAddr.new(range).include?(IPAddr.new(ip))
      else
        ip == range
      end
    rescue IPAddr::InvalidAddressError
      false
    end

    def log_webhook(provider, data)
      Rails.logger.info({
        event: "webhook_received",
        provider: provider,
        data: data.except(:sensitive_fields),
        ip: request.remote_ip
      }.to_json)
    end
  end
end