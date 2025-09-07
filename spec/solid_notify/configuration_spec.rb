# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidNotify::Configuration do
  let(:config) { described_class.new }
  
  describe "default values" do
    it "sets default retry configuration" do
      expect(config.max_retries).to eq(5)
      expect(config.retry_delays).to eq([0, 3, 30, 300, 1800])
    end
    
    it "sets default circuit breaker configuration" do
      expect(config.circuit_breaker_threshold).to eq(5)
      expect(config.circuit_breaker_timeout).to eq(5.minutes)
    end
    
    it "sets default dead letter configuration" do
      expect(config.dead_letter_threshold).to eq(10)
      expect(config.notify_on_dead_letter).to be true
      expect(config.admin_emails).to eq([])
    end
    
    it "sets default queue name" do
      expect(config.queue_name).to eq("notifications")
    end
    
    it "initializes channel settings with retry strategies" do
      expect(config.channel_settings[:email]).to be_a(SolidNotify::Configuration::RetryStrategy)
      expect(config.channel_settings[:sms]).to be_a(SolidNotify::Configuration::RetryStrategy)
      expect(config.channel_settings[:telegram]).to be_a(SolidNotify::Configuration::RetryStrategy)
      expect(config.channel_settings[:whatsapp]).to be_a(SolidNotify::Configuration::RetryStrategy)
    end
  end
  
  describe "RetryStrategy" do
    let(:strategy) { SolidNotify::Configuration::RetryStrategy.new }
    
    describe "#calculate_wait_time" do
      context "with exponential backoff" do
        before { strategy.backoff = :exponential }
        
        it "calculates exponential wait times" do
          expect(strategy.calculate_wait_time(1)).to eq(1)
          expect(strategy.calculate_wait_time(2)).to eq(2)
          expect(strategy.calculate_wait_time(3)).to eq(4)
          expect(strategy.calculate_wait_time(4)).to eq(8)
        end
        
        it "respects max interval" do
          strategy.max_interval = 10
          expect(strategy.calculate_wait_time(10)).to eq(10)
        end
      end
      
      context "with exponential backoff with jitter" do
        before { strategy.backoff = :exponential_with_jitter }
        
        it "adds randomization to wait times" do
          wait_times = (1..5).map { strategy.calculate_wait_time(3) }
          expect(wait_times.uniq.size).to be > 1 # Should have variation
          expect(wait_times.all? { |t| t >= 3.2 && t <= 4.8 }).to be true # Within 20% of 4
        end
      end
      
      context "with linear backoff" do
        before { strategy.backoff = :linear }
        
        it "calculates linear wait times" do
          expect(strategy.calculate_wait_time(1)).to eq(1)
          expect(strategy.calculate_wait_time(2)).to eq(2)
          expect(strategy.calculate_wait_time(3)).to eq(3)
          expect(strategy.calculate_wait_time(4)).to eq(4)
        end
      end
      
      context "with constant backoff" do
        before do
          strategy.backoff = :constant
          strategy.base_interval = 5
        end
        
        it "returns constant wait time" do
          expect(strategy.calculate_wait_time(1)).to eq(5)
          expect(strategy.calculate_wait_time(5)).to eq(5)
          expect(strategy.calculate_wait_time(10)).to eq(5)
        end
      end
    end
  end
  
  describe "adapter configurations" do
    describe "EmailConfig" do
      let(:email_config) { config.adapters.email }
      
      it "has retry strategy" do
        expect(email_config.retry_strategy).to be_a(SolidNotify::Configuration::RetryStrategy)
        expect(email_config.retry_strategy.max_retries).to eq(3)
      end
    end
    
    describe "SmsConfig" do
      let(:sms_config) { config.adapters.sms }
      
      it "has retry strategy with jitter" do
        expect(sms_config.retry_strategy).to be_a(SolidNotify::Configuration::RetryStrategy)
        expect(sms_config.retry_strategy.max_retries).to eq(5)
        expect(sms_config.retry_strategy.backoff).to eq(:exponential_with_jitter)
      end
    end
    
    describe "TelegramConfig" do
      let(:telegram_config) { config.adapters.telegram }
      
      it "has linear retry strategy" do
        expect(telegram_config.retry_strategy).to be_a(SolidNotify::Configuration::RetryStrategy)
        expect(telegram_config.retry_strategy.max_retries).to eq(3)
        expect(telegram_config.retry_strategy.backoff).to eq(:linear)
      end
    end
    
    describe "WhatsappConfig" do
      let(:whatsapp_config) { config.adapters.whatsapp }
      
      it "has exponential retry strategy" do
        expect(whatsapp_config.retry_strategy).to be_a(SolidNotify::Configuration::RetryStrategy)
        expect(whatsapp_config.retry_strategy.max_retries).to eq(4)
        expect(whatsapp_config.retry_strategy.backoff).to eq(:exponential)
      end
    end
  end
  
  describe "configuration block" do
    it "allows setting custom values" do
      config = described_class.new
      
      config.max_retries = 10
      config.circuit_breaker_threshold = 3
      config.admin_emails = ["admin@example.com", "ops@example.com"]
      
      expect(config.max_retries).to eq(10)
      expect(config.circuit_breaker_threshold).to eq(3)
      expect(config.admin_emails).to eq(["admin@example.com", "ops@example.com"])
    end
    
    it "allows configuring channel-specific retry strategies" do
      config = described_class.new
      
      config.channel_settings[:email].max_retries = 1
      config.channel_settings[:email].backoff = :constant
      
      expect(config.channel_settings[:email].max_retries).to eq(1)
      expect(config.channel_settings[:email].backoff).to eq(:constant)
    end
  end
end