# frozen_string_literal: true

class CreateBroadcastMessages < ActiveRecord::Migration[7.1]
  def change
    create_table :broadcast_messages do |t|
      t.references :broadcast_campaign, null: false, foreign_key: true
      t.references :contact, null: false, foreign_key: true
      t.references :conversation, foreign_key: true
      t.datetime :scheduled_at, null: false
      t.datetime :sent_at
      t.string :status, null: false, default: 'scheduled'
      t.text :spun_text
      t.text :error_message
      t.timestamps
    end
    add_index :broadcast_messages, [:broadcast_campaign_id, :contact_id], unique: true
    add_index :broadcast_messages, [:status, :scheduled_at]
  end
end
