# frozen_string_literal: true

class AddStartDateToBroadcastCampaigns < ActiveRecord::Migration[7.0]
  def change
    add_column :broadcast_campaigns, :start_date, :date
  end
end
