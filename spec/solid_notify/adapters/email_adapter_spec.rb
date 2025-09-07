# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidNotify::Adapters::EmailAdapter do
  let(:adapter) { described_class.new }
  let(:notification) do
    SolidNotify::Notification.new(
      id: 1,
      recipient: "user@example.com",
      message: "Test message",
      channel: "email",
      template: nil,
      template_data: nil,
      delivery_metadata: {}
    )
  end
  
  before do
    allow(SolidNotify.configuration.adapters.email).to receive(:from_address)
      .and_return("notifications@example.com")
    allow(SolidNotify.configuration.adapters.email).to receive(:delivery_method)
      .and_return(:test)
  end
  
  describe "#deliver" do
    context "with valid recipient" do
      it "sends email successfully" do
        mail_message = double("Mail::Message")
        allow(mail_message).to receive(:message_id).and_return("msg-123")
        
        mailer = double("NotificationMailer")
        allow(adapter).to receive(:build_mailer).and_return(mailer)
        allow(mailer).to receive(:deliver_now).and_return(mail_message)
        
        result = adapter.deliver(notification)
        
        expect(result[:status]).to eq(:success)
        expect(result[:external_id]).to eq("msg-123")
        expect(result[:metadata]).to include(:message_id, :delivered_at)
      end
    end
    
    context "with invalid email" do
      let(:notification) do
        SolidNotify::Notification.new(
          recipient: "invalid-email",
          channel: "email"
        )
      end
      
      it "raises validation error" do
        expect { adapter.deliver(notification) }
          .to raise_error(SolidNotify::ValidationError, /Invalid email address/)
      end
    end
    
    context "with SMTP authentication error" do
      it "raises authentication error" do
        allow(adapter).to receive(:build_mailer)
          .and_raise(Net::SMTPAuthenticationError.new("401 Unauthorized"))
        
        expect { adapter.deliver(notification) }
          .to raise_error(SolidNotify::AuthenticationError)
      end
    end
    
    context "with temporary failure" do
      it "raises temporary failure error" do
        allow(adapter).to receive(:build_mailer)
          .and_raise(Net::SMTPServerBusy.new("Server busy"))
        
        expect { adapter.deliver(notification) }
          .to raise_error(SolidNotify::TemporaryFailureError)
      end
    end
  end
  
  describe "#validate_recipient" do
    it "validates email format" do
      expect { adapter.validate_recipient("valid@example.com") }
        .not_to raise_error
      
      expect { adapter.validate_recipient("invalid-email") }
        .to raise_error(SolidNotify::ValidationError)
      
      expect { adapter.validate_recipient("user@") }
        .to raise_error(SolidNotify::ValidationError)
      
      expect { adapter.validate_recipient("@example.com") }
        .to raise_error(SolidNotify::ValidationError)
    end
  end
  
  describe "#supports_templates?" do
    it "returns true" do
      expect(adapter.supports_templates?).to be true
    end
  end
  
  describe "#supports_attachments?" do
    it "returns true" do
      expect(adapter.supports_attachments?).to be true
    end
  end
  
  describe "#max_message_length" do
    it "returns nil (no limit)" do
      expect(adapter.max_message_length).to be_nil
    end
  end
  
  describe "NotificationMailer" do
    let(:config) { SolidNotify.configuration.adapters.email }
    let(:mailer) { SolidNotify::Adapters::EmailAdapter::NotificationMailer.new(notification, config) }
    
    before do
      allow(config).to receive(:from_address).and_return("test@example.com")
      allow(config).to receive(:delivery_method).and_return(:test)
      allow(config).to receive(:smtp_settings).and_return({})
    end
    
    it "builds email with correct parameters" do
      mail = double("Mail")
      allow(mailer).to receive(:mail).and_return(mail)
      allow(mail).to receive(:deliver_now)
      
      expect(mailer).to receive(:mail).with(
        hash_including(
          to: "user@example.com",
          from: "test@example.com",
          subject: "Notification"
        )
      )
      
      mailer.deliver_now
    end
    
    context "with HTML template" do
      let(:notification) do
        SolidNotify::Notification.new(
          id: 1,
          recipient: "user@example.com",
          message: "<h1>HTML Message</h1>",
          channel: "email",
          template: "welcome",
          template_data: { format: "html", name: "John" },
          delivery_metadata: { subject: "Welcome!" }
        )
      end
      
      it "renders HTML and text versions" do
        mail = double("Mail")
        allow(mailer).to receive(:mail).and_yield(double(html: nil, text: nil)).and_return(mail)
        allow(mail).to receive(:deliver_now)
        
        mailer.deliver_now
      end
    end
  end
end