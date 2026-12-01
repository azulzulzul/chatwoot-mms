# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BroadcastCampaignScheduler do
  describe '#perform' do
    it 'prioritizes contacts with more incoming messages when scheduling' do
      account = create(:account)
      inbox = create(:inbox, account: account)
      frequent_contact = create(:contact, :with_phone_number, account: account)
      rare_contact = create(:contact, :with_phone_number, account: account)
      frequent_inbox = create(:contact_inbox, inbox: inbox, contact: frequent_contact)
      rare_inbox = create(:contact_inbox, inbox: inbox, contact: rare_contact)
      frequent_conversation = create(:conversation, account: account, inbox: inbox, contact: frequent_contact,
                                                    contact_inbox: frequent_inbox)
      rare_conversation = create(:conversation, account: account, inbox: inbox, contact: rare_contact,
                                                contact_inbox: rare_inbox)
      create_list(:message, 3,
                  account: account, inbox: inbox, conversation: frequent_conversation, message_type: :incoming)
      create(:message, account: account, inbox: inbox, conversation: rare_conversation, message_type: :incoming)
      campaign = BroadcastCampaign.create!(account: account, inbox: inbox, title: 'Test', template: 'Hello',
                                           messages_per_window: 2, min_gap_minutes: 0)
      scheduled_contacts = described_class.new(campaign).perform.order(:scheduled_at, :id).pluck(:contact_id)

      expect(scheduled_contacts).to eq([frequent_contact.id, rare_contact.id])
    end
  end
end
