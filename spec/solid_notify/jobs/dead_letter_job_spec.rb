# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidNotify::DeadLetterJob, type: :job do
  include ActiveJob::TestHelper
  
  let(:notification) do
    create(
      :solid_notify_notification,
      status: "failed",
      retry_count: 10,
      error_message: "Max retries exceeded"
    )
  end
  
  let(:job) { described_class.new }
  
  describe "#perform" do
    it "marks notification as dead letter" do
      job.perform(notification.id)
      
      notification.reload
      expect(notification.status).to eq("dead_letter")
      expect(notification.metadata["dead_letter_processed_at"]).to be_present
      expect(notification.metadata["requires_manual_intervention"]).to be true
    end
    
    it "logs to dead letter storage" do
      logger = SolidNotify::RailsCompat.logger
      expect(logger).to receive(:error) do |message|
        parsed = JSON.parse(message)
        expect(parsed["event"]).to eq("dead_letter_notification")
        expect(parsed["notification_id"]).to eq(notification.id)
      end
      
      job.perform(notification.id)
    end
    
    it "instruments the dead letter processing" do
      events = []
      
      ActiveSupport::Notifications.subscribe("dead_letter_processing.solid_notify") do |_, _, _, _, payload|
        events << payload
      end
      
      job.perform(notification.id)
      
      expect(events).not_to be_empty
      expect(events.first[:notification_id]).to eq(notification.id)
      expect(events.first[:channel]).to eq(notification.channel)
    end
    
    context "when admin notification is enabled" do
      before do
        allow(SolidNotify.configuration).to receive(:notify_on_dead_letter).and_return(true)
        allow(SolidNotify.configuration).to receive(:admin_emails).and_return(["admin@example.com"])
      end
      
      it "sends notification to administrators" do
        mailer = double("AdminNotificationMailer")
        allow(SolidNotify::AdminNotificationMailer).to receive(:dead_letter_notification).and_return(mailer)
        expect(mailer).to receive(:deliver_later)
        
        job.perform(notification.id)
      end
      
      it "handles mailer errors gracefully" do
        allow(SolidNotify::AdminNotificationMailer).to receive(:dead_letter_notification).and_raise(StandardError)
        
        logger = SolidNotify::RailsCompat.logger
        allow(logger).to receive(:error) # Allow other error calls
        expect(logger).to receive(:error).with(/Failed to notify administrators/)
        
        expect { job.perform(notification.id) }.not_to raise_error
      end
    end
    
    context "when admin notification is disabled" do
      before do
        allow(SolidNotify.configuration).to receive(:notify_on_dead_letter).and_return(false)
      end
      
      it "does not send admin notification" do
        expect(SolidNotify::AdminNotificationMailer).not_to receive(:dead_letter_notification)
        
        job.perform(notification.id)
      end
    end
  end
  
  describe "queue configuration" do
    it "uses dead_letter_notifications queue" do
      expect(job.queue_name).to eq("dead_letter_notifications")
    end
  end
  
  describe "logging format" do
    it "includes all necessary information in log" do
      logged_message = nil
      
      logger = SolidNotify::RailsCompat.logger
      allow(logger).to receive(:error) do |message|
        logged_message = JSON.parse(message)
      end
      
      job.perform(notification.id)
      
      expect(logged_message).to include(
        "event" => "dead_letter_notification",
        "notification_id" => notification.id,
        "channel" => notification.channel,
        "recipient" => notification.recipient,
        "retry_count" => notification.retry_count,
        "error_message" => notification.error_message
      )
    end
  end
end