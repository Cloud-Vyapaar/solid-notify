# frozen_string_literal: true

FactoryBot.define do
  factory :solid_notify_notification, class: 'SolidNotify::Notification' do
    recipient { "test@example.com" }
    channel { "email" }
    message { "Test message" }
    status { "pending" }
    retry_count { 0 }
    delivery_metadata { {} }
  end
end