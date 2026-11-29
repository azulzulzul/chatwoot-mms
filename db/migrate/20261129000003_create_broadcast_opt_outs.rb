# frozen_string_literal: true

class CreateBroadcastOptOuts < ActiveRecord::Migration[7.1]
  def change
    create_table :broadcast_opt_outs do |t|
      t.references :account, null: false, foreign_key: true
      t.references :contact, null: false, foreign_key: true
      t.string :phone_number
      t.datetime :created_at, null: false
    end
    add_index :broadcast_opt_outs, [:account_id, :contact_id], unique: true
  end
end
