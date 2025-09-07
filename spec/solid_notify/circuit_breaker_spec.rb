# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidNotify::CircuitBreaker do
  let(:breaker) do
    described_class.new(
      "test_service",
      failure_threshold: 3,
      success_threshold: 2,
      timeout: 5.seconds
    )
  end
  
  describe "#call" do
    context "when circuit is closed" do
      it "executes the block successfully" do
        result = breaker.call { "success" }
        expect(result).to eq("success")
        expect(breaker).to be_closed
      end
      
      it "counts failures" do
        3.times do
          expect { breaker.call { raise StandardError, "error" } }.to raise_error(StandardError)
        end
        
        expect(breaker).to be_open
        expect(breaker.failure_count).to eq(3)
      end
    end
    
    context "when circuit is open" do
      before do
        3.times do
          begin
            breaker.call { raise StandardError }
          rescue StandardError
          end
        end
      end
      
      it "raises CircuitOpenError without executing block" do
        executed = false
        
        expect do
          breaker.call { executed = true }
        end.to raise_error(SolidNotify::CircuitOpenError)
        
        expect(executed).to be false
      end
      
      it "transitions to half-open after timeout" do
        Timecop.travel(6.seconds.from_now) do
          executed = false
          
          result = breaker.call { executed = true; "success" }
          
          expect(executed).to be true
          expect(result).to eq("success")
          expect(breaker).to be_half_open
        end
      end
    end
    
    context "when circuit is half-open" do
      before do
        puts "Breaker config: failure_threshold=#{breaker.instance_variable_get(:@failure_threshold)}, success_threshold=#{breaker.instance_variable_get(:@success_threshold)}"
        # Trip the circuit
        3.times do
          begin
            breaker.call { raise StandardError }
          rescue StandardError
          end
        end
        puts "State after tripping: #{breaker.state}"
        
        # Wait for timeout to make it eligible for half-open
        # But don't actually transition yet - let the test do that
        Timecop.travel 6.seconds.from_now
        puts "State after timeout: #{breaker.state}"
      end
      
      it "closes after success threshold is met" do
        Timecop.travel 7.seconds.from_now do
          puts "State before test: #{breaker.state}"
          # First call should transition to half-open and count as first success
          breaker.call { "success" }
          puts "State after first success: #{breaker.state}"
          expect(breaker).to be_half_open
          
          # Second success - should close
          breaker.call { "success" }
          puts "State after second success: #{breaker.state}"
          expect(breaker).to be_closed
        end
      end
      
      it "reopens on failure" do
        Timecop.travel 7.seconds.from_now do
          # First call should transition to half-open
          expect(breaker).to be_open # Still open before first call
          
          expect { breaker.call { raise StandardError } }.to raise_error(StandardError)
          
          expect(breaker).to be_open
        end
      end
    end
  end
  
  describe "#reset" do
    it "resets the circuit to closed state" do
      # Trip the circuit
      3.times do
        begin
          breaker.call { raise StandardError }
        rescue StandardError
        end
      end
      
      expect(breaker).to be_open
      
      breaker.reset
      
      expect(breaker).to be_closed
      expect(breaker.failure_count).to eq(0)
      expect(breaker.last_failure_time).to be_nil
    end
  end
  
  describe "#trip" do
    it "manually opens the circuit" do
      expect(breaker).to be_closed
      
      breaker.trip
      
      expect(breaker).to be_open
      expect(breaker.last_failure_time).to be_present
    end
  end
  
  describe "state change notifications" do
    let(:state_changes) { [] }
    let(:breaker_with_callback) do
      described_class.new(
        "test_service",
        failure_threshold: 2,
        on_state_change: ->(name, state) { state_changes << [name, state] }
      )
    end
    
    it "notifies on state changes" do
      # Trip to open
      2.times do
        begin
          breaker_with_callback.call { raise StandardError }
        rescue StandardError
        end
      end
      
      expect(state_changes).to include(["test_service", :open])
      
      # Transition to half-open
      Timecop.travel 61.seconds.from_now do
        breaker_with_callback.call { "success" }
      end
      
      expect(state_changes).to include(["test_service", :half_open])
    end
  end
  
  describe "instrumentation" do
    it "instruments state changes" do
      events = []
      
      ActiveSupport::Notifications.subscribe("circuit_breaker.solid_notify") do |_, _, _, _, payload|
        events << payload
      end
      
      3.times do
        begin
          breaker.call { raise StandardError }
        rescue StandardError
        end
      end
      
      expect(events).not_to be_empty
      expect(events.last[:state]).to eq(:open)
      expect(events.last[:name]).to eq("test_service")
    end
  end
end