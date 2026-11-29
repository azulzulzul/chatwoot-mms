# frozen_string_literal: true

class BroadcastCampaign < ApplicationRecord
  belongs_to :account
  belongs_to :inbox
  has_many :broadcast_messages, dependent: :destroy
  has_many_attached :images

  enum :status, { active: 'active', paused: 'paused', completed: 'completed' }

  validates :title, :template, presence: true
  validates :count_mode, inclusion: { in: %w[fixed random] }
  validates :messages_per_window, numericality: { only_integer: true, greater_than: 0 }
  validates :min_gap_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :inbox_belongs_to_account

  private

  def inbox_belongs_to_account
    errors.add(:inbox, 'must belong to this account') if inbox && inbox.account_id != account_id
  end
end
