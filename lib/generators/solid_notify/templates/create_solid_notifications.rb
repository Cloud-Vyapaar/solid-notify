# frozen_string_literal: true

class CreateSolidNotifications < ActiveRecord::Migration<%= migration_version %>
  def change
    create_table :solid_notifications do |t|
      t.string :recipient, null: false
      t.string :channel, null: false
      t.text :message
      t.string :template
      t.json :template_data
      t.string :status, default: "pending"
      t.text :error_message
      t.integer :retry_count, default: 0
      t.string :external_id
      t.json :delivery_metadata
      t.string :idempotency_key
      t.string :priority, default: "normal"
      t.datetime :delivered_at
      t.datetime :failed_at
      t.timestamps

      t.index [:status, :created_at], name: "index_solid_notifications_on_status_and_created_at"
      t.index :recipient, name: "index_solid_notifications_on_recipient"
      t.index :idempotency_key, unique: true, name: "index_solid_notifications_on_idempotency_key"
      t.index :external_id, name: "index_solid_notifications_on_external_id"
      t.index :channel, name: "index_solid_notifications_on_channel"
      t.index [:recipient, :channel], name: "index_solid_notifications_on_recipient_and_channel"
    end
  end
end