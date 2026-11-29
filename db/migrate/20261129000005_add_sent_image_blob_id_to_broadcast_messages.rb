# frozen_string_literal: true

class AddSentImageBlobIdToBroadcastMessages < ActiveRecord::Migration[7.0]
  def change
    add_column :broadcast_messages, :sent_image_blob_id, :bigint
    add_index :broadcast_messages, :sent_image_blob_id
  end
end
