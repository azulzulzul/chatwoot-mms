# frozen_string_literal: true

class BroadcastMessage < ApplicationRecord
  belongs_to :broadcast_campaign
  belongs_to :contact
  belongs_to :conversation, optional: true
  belongs_to :account, optional: true
  belongs_to :sent_image_blob, class_name: 'ActiveStorage::Blob', optional: true

  enum :status, { scheduled: 'scheduled', processing: 'processing', sent: 'sent', failed: 'failed', opt_out: 'opt_out' }
  validates :scheduled_at, presence: true
  validates :contact_id, uniqueness: { scope: :broadcast_campaign_id }
end
