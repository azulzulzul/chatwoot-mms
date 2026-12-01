# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BroadcastCampaignRescheduler do
  it 'reschedules only scheduled messages in id order and preserves sent history' do
    account = create(:account)
    inbox = create(:inbox, account: account)
    contacts = create_list(:contact, 3, account: account)
    contacts.each { |contact| create(:contact_inbox, inbox: inbox, contact: contact) }
    campaign = BroadcastCampaign.create!(account: account, inbox: inbox, title: 'Test', template: 'Hello',
                                         messages_per_window: 2, min_gap_minutes: 0)
    sent = BroadcastMessage.create!(broadcast_campaign: campaign, contact: contacts[0],
                                    scheduled_at: 1.day.ago, status: :sent, sent_at: 1.day.ago)
    first = BroadcastMessage.create!(broadcast_campaign: campaign, contact: contacts[1],
                                     scheduled_at: 2.days.from_now, status: :scheduled)
    second = BroadcastMessage.create!(broadcast_campaign: campaign, contact: contacts[2],
                                      scheduled_at: 3.days.from_now, status: :scheduled)

    result = described_class.new(campaign).perform

    expect(first.reload.scheduled_at).to be < second.reload.scheduled_at
    expect(sent.reload.status).to eq('sent')
    expect(result[:scheduled]).to eq(2)
    expect(result[:sent]).to eq(1)
  end
end
