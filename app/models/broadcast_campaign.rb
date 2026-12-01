# frozen_string_literal: true

class BroadcastCampaign < ApplicationRecord
  belongs_to :account
  belongs_to :inbox
  has_many :broadcast_messages, dependent: :destroy
  has_many_attached :images

  enum :status, { active: 'active', paused: 'paused', completed: 'completed', cancelled: 'cancelled' }

  validates :title, :template, presence: true
  validates :count_mode, inclusion: { in: %w[fixed random] }
  validates :messages_per_window, numericality: { only_integer: true, greater_than: 0 }
  validates :min_gap_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :inbox_belongs_to_account
  validate :start_date_cannot_be_in_the_past, on: :create, if: -> { start_date.present? }

  private

  def start_date_cannot_be_in_the_past
    errors.add(:start_date, 'tidak boleh di masa lalu') if start_date < Time.zone.today
  end

  def inbox_belongs_to_account
    errors.add(:inbox, 'must belong to this account') if inbox && inbox.account_id != account_id
  end
end
