# frozen_string_literal: true

class CreateBroadcastCampaigns < ActiveRecord::Migration[7.1]
  def change
    create_table :broadcast_campaigns do |t|
      t.references :account, null: false, foreign_key: true
      t.references :inbox, null: false, foreign_key: true
      t.string :title, null: false
      t.text :template, null: false
      t.string :window_start, null: false, default: '08:00'
      t.string :window_end, null: false, default: '15:30'
      t.integer :messages_per_window, null: false, default: 5
      t.integer :min_gap_minutes, null: false, default: 30
      t.string :status, null: false, default: 'active'
      t.integer :consecutive_failures, null: false, default: 0
      t.string :audience_scope, null: false, default: 'all_opted_in'
      t.timestamps
    end
  end
end
