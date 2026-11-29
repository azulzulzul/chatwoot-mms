# frozen_string_literal: true

class BroadcastOptOut < ApplicationRecord
  belongs_to :account
  belongs_to :contact
  validates :contact_id, uniqueness: { scope: :account_id }
end
