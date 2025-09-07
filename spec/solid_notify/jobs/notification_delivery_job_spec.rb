# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidNotify::NotificationDeliveryJob, type: :job do
  include ActiveJob::TestHelper
  
  let(:notification) { create(:solid_notify_notification, channel: "email") }
  let(:job) { described_class.new }
  
  describe "#perform" do
    context "when notification is pending" do
      it "processes the notification" do
        adapter = instance_double(SolidNotify::Adapters::EmailAdapter)
        allow(SolidNotify::Adapters::EmailAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:deliver).and_return(status: :success, external_id: "msg-123")
        
        job.perform(notification.id)
        
        expect(notification.reload.status).to eq("delivered")
      end
      
      it "instruments the delivery" do
        adapter = instance_double(SolidNotify::Adapters::EmailAdapter)
        allow(SolidNotify::Adapters::EmailAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:deliver).and_return(status: :success)
        
        events = []
        ActiveSupport::Notifications.subscribe("deliver.solid_notify") do |event|
          events << event
        end
        
        job.perform(notification.id)
        
        expect(events).not_to be_empty
        expect(events.first.payload[:channel]).to eq("email")
      end
    end
    
    context "when notification is already delivered" do
      before { notification.update!(status: "delivered") }
      
      it "skips processing" do
        adapter = instance_double(SolidNotify::Adapters::EmailAdapter)
        expect(SolidNotify::Adapters::EmailAdapter).not_to receive(:new)
        
        job.perform(notification.id)
      end
    end
    
    context "when notification is cancelled" do
      before { notification.update!(status: "cancelled") }
      
      it "skips processing" do
        adapter = instance_double(SolidNotify::Adapters::EmailAdapter)
        expect(SolidNotify::Adapters::EmailAdapter).not_to receive(:new)
        
        job.perform(notification.id)
      end
    end
    
    context "when circuit breaker is open" do
      before do
        allow(job).to receive(:circuit_breaker_open?).with("email").and_return(true)
      end
      
      it "reschedules the notification" do
        expect(described_class).to receive(:set).with(wait: 5.minutes).and_call_original
        
        job.perform(notification.id)
        
        expect(notification.reload.status).to eq("circuit_breaker_open")
      end
    end
  end
  
  describe "retry behavior" do
    context "when delivery fails with temporary error" do
      it "retries with exponential backoff" do
        allow(job).to receive(:custom_wait_time).with(1).and_return(2.seconds)
        
        adapter = instance_double(SolidNotify::Adapters::EmailAdapter)
        allow(SolidNotify::Adapters::EmailAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:deliver).and_raise(SolidNotify::TemporaryFailureError)
        
        expect { job.perform(notification.id) }.to raise_error(SolidNotify::TemporaryFailureError)
        expect(notification.reload.status).to eq("temporary_failure")
      end
    end
    
    context "when rate limited" do
      it "reschedules with specified wait time" do
        adapter = instance_double(SolidNotify::Adapters::EmailAdapter)
        allow(SolidNotify::Adapters::EmailAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:deliver).and_raise(
          SolidNotify::RateLimitError.new("Rate limited", retry_after: 30.seconds)
        )
        
        expect(described_class).to receive(:set).with(wait: 30.seconds).and_call_original
        
        job.perform(notification.id)
        
        expect(notification.reload.status).to eq("rate_limited")
      end
    end
    
    context "when max retries exceeded" do
      before { notification.update!(retry_count: 10) }
      
      it "sends to dead letter queue" do
        allow(job).to receive(:max_retry_attempts).and_return(10)
        expect(SolidNotify::DeadLetterJob).to receive(:perform_later).with(notification.id)
        
        # Simulate the retry_on callback being triggered
        error = StandardError.new("Failed")
        notification.increment!(:retry_count) # This makes retry_count = 11
        job.send(:send_to_dead_letter_queue, notification, error)
      end
    end
  end
  
  describe "#custom_wait_time" do
    it "calculates exponential backoff with jitter" do
      wait_times = (1..5).map { |i| job.send(:custom_wait_time, i).to_i }
      
      # Check exponential growth
      expect(wait_times[1]).to be > wait_times[0]
      expect(wait_times[2]).to be > wait_times[1]
      
      # Check max cap at 1 hour
      expect(job.send(:custom_wait_time, 20)).to be <= 3600.seconds
    end
  end
  
  describe "circuit breaker integration" do
    let(:circuit_breaker) { instance_double(SolidNotify::CircuitBreaker) }
    
    before do
      allow(SolidNotify::CircuitBreakerManager.instance)
        .to receive(:breaker_for).with("email").and_return(circuit_breaker)
    end
    
    it "records provider failures" do
      adapter = instance_double(SolidNotify::Adapters::EmailAdapter)
      allow(SolidNotify::Adapters::EmailAdapter).to receive(:new).and_return(adapter)
      allow(adapter).to receive(:deliver).and_raise(StandardError)
      
      expect(job).to receive(:record_provider_failure).with("email")
      
      expect { job.perform(notification.id) }.to raise_error(StandardError)
    end
    
    it "resets circuit breaker on success" do
      adapter = instance_double(SolidNotify::Adapters::EmailAdapter)
      allow(SolidNotify::Adapters::EmailAdapter).to receive(:new).and_return(adapter)
      allow(adapter).to receive(:deliver).and_return(status: :success)
      
      expect(job).to receive(:reset_circuit_breaker).with("email")
      
      job.perform(notification.id)
    end
  end
  
  describe "dead letter queue" do
    it "moves notification to dead letter after max retries" do
      notification.update!(retry_count: 5)
      allow(job).to receive(:max_retry_attempts).and_return(5)
      
      expect(SolidNotify::DeadLetterJob).to receive(:perform_later).with(notification.id)
      
      job.send(:send_to_dead_letter_queue, notification, StandardError.new("Final error"))
      
      expect(notification.reload.status).to eq("failed")
      expect(notification.metadata["dead_letter_at"]).to be_present
    end
    
    it "instruments dead letter event" do
      events = []
      ActiveSupport::Notifications.subscribe("dead_letter.solid_notify") do |_, _, _, _, payload|
        events << payload
      end
      
      job.send(:send_to_dead_letter_queue, notification, StandardError.new("Error"))
      
      expect(events).not_to be_empty
      expect(events.first[:notification_id]).to eq(notification.id)
    end
  end
  
  describe "priority queue routing" do
    it "routes high priority notifications to high priority queue" do
      high_priority_notification = create(
        :solid_notify_notification,
        priority: "high"
      )
      
      job = described_class.new
      job.arguments = [high_priority_notification.id]
      
      expect(job.queue_name).to eq("high_priority_notifications")
    end
    
    it "routes normal notifications to standard queue" do
      normal_notification = create(
        :solid_notify_notification,
        priority: "normal"
      )
      
      job = described_class.new
      job.arguments = [normal_notification.id]
      
      expect(job.queue_name).to eq("notifications")
    end
  end
end