# frozen_string_literal: true

require "rails_helper"
require "webmock/rspec"

RSpec.describe SolidNotify::Adapters::SmsAdapter do
  around do |example|
    RSpec::Mocks.configuration.verify_doubled_constant_names = false
    example.run
    RSpec::Mocks.configuration.verify_doubled_constant_names = true
  end
  
  let(:adapter) { described_class.new }
  let(:notification) do
    OpenStruct.new(
      id: 1,
      recipient: "+15551234567",
      message: "Test SMS",
      channel: "sms"
    )
  end
  
  before do
    allow(SolidNotify.configuration.adapters.sms).to receive(:account_sid)
      .and_return("ACtest")
    allow(SolidNotify.configuration.adapters.sms).to receive(:auth_token)
      .and_return("token123")
    allow(SolidNotify.configuration.adapters.sms).to receive(:from_number)
      .and_return("+15559876543")
    allow(SolidNotify.configuration.adapters.sms).to receive(:provider)
      .and_return(:twilio)
  end
  
  describe "#deliver" do
    context "with valid phone number" do
      before do
        stub_request(:post, "https://api.twilio.com/2010-04-01/Accounts/ACtest/Messages.json")
          .to_return(
            status: 201,
            body: { sid: "SM123", status: "queued" }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end
      
      it "sends SMS successfully" do
        result = adapter.deliver(notification)
        
        expect(result[:status]).to eq(:success)
        expect(result[:external_id]).to eq("SM123")
        expect(result[:metadata]).to include(:sid, :segments, :status)
      end
    end
    
    context "with invalid phone number" do
      let(:notification) do
        OpenStruct.new(
          id: 1,
          recipient: "invalid-phone",
          message: "Test SMS",
          channel: "sms"
        )
      end
      
      it "raises validation error" do
        expect { adapter.deliver(notification) }
          .to raise_error(SolidNotify::ValidationError, /Invalid phone number/)
      end
    end
    
    context "with long message" do
      let(:notification) do
        OpenStruct.new(
          id: 1,
          recipient: "+15551234567",
          message: "A" * 200, # Longer than single SMS
          channel: "sms"
        )
      end
      
      it "segments the message" do
        allow(adapter).to receive(:send_twilio_request).and_return(
          { success: true, sid: "SM123", status: "queued" }
        )
        
        result = adapter.deliver(notification)
        
        expect(result[:status]).to eq(:success)
        expect(result[:metadata][:segments]).to eq(2)
      end
    end
    
    context "with Twilio error responses" do
      it "handles authentication error" do
        stub_request(:post, "https://api.twilio.com/2010-04-01/Accounts/ACtest/Messages.json")
          .to_return(
            status: 401,
            body: { message: "Authentication failed" }.to_json
          )
        
        expect { adapter.deliver(notification) }
          .to raise_error(SolidNotify::AuthenticationError)
      end
      
      it "handles rate limit error" do
        stub_request(:post, "https://api.twilio.com/2010-04-01/Accounts/ACtest/Messages.json")
          .to_return(
            status: 429,
            body: { message: "Rate limit exceeded" }.to_json
          )
        
        expect { adapter.deliver(notification) }
          .to raise_error(SolidNotify::RateLimitError)
      end
      
      it "handles server error" do
        stub_request(:post, "https://api.twilio.com/2010-04-01/Accounts/ACtest/Messages.json")
          .to_return(
            status: 500,
            body: { message: "Server error" }.to_json
          )
        
        expect { adapter.deliver(notification) }
          .to raise_error(SolidNotify::TemporaryFailureError)
      end
    end
  end
  
  describe "#validate_recipient" do
    it "validates E.164 format" do
      expect { adapter.validate_recipient("+15551234567") }
        .not_to raise_error
      
      expect { adapter.validate_recipient("15551234567") }
        .not_to raise_error # Will be normalized
      
      expect { adapter.validate_recipient("555-123-4567") }
        .not_to raise_error # Will be normalized
      
      expect { adapter.validate_recipient("invalid") }
        .to raise_error(SolidNotify::ValidationError)
    end
  end
  
  describe "#normalize_phone_number" do
    it "normalizes various phone formats" do
      expect(adapter.send(:normalize_phone_number, "5551234567"))
        .to eq("+15551234567")
      
      expect(adapter.send(:normalize_phone_number, "+15551234567"))
        .to eq("+15551234567")
      
      expect(adapter.send(:normalize_phone_number, "1-555-123-4567"))
        .to eq("+15551234567")
      
      expect(adapter.send(:normalize_phone_number, "(555) 123-4567"))
        .to eq("+15551234567")
    end
  end
  
  describe "#segment_message" do
    it "doesn't segment short messages" do
      segments = adapter.send(:segment_message, "Short message")
      expect(segments).to eq(["Short message"])
    end
    
    it "segments long messages with indicators" do
      long_message = "A" * 200
      segments = adapter.send(:segment_message, long_message)
      
      expect(segments.length).to eq(2)
      expect(segments[0]).to start_with("(1/2)")
      expect(segments[1]).to start_with("(2/2)")
    end
  end
  
  describe "#supports_templates?" do
    it "returns false" do
      expect(adapter.supports_templates?).to be false
    end
  end
  
  describe "#supports_attachments?" do
    it "returns false" do
      expect(adapter.supports_attachments?).to be false
    end
  end
  
  describe "#max_message_length" do
    it "returns 1600" do
      expect(adapter.max_message_length).to eq(1600)
    end
  end
end