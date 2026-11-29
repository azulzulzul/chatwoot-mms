# frozen_string_literal: true

class AddCountModeToBroadcastCampaigns < ActiveRecord::Migration[7.1]
  def change
    add_column :broadcast_campaigns, :count_mode, :string, default: 'fixed', null: false
    add_column :broadcast_campaigns, :daily_quota, :integer
  end
end
