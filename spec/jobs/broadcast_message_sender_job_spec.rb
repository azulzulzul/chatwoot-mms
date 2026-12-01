# frozen_string_literal: true

require 'rails_helper'

RSpec.describe BroadcastMessageSenderJob do
  def create_broadcast_message(status: 'scheduled', scheduled_at: 1.minute.ago)
    account = create(:account)
    inbox = create(:inbox, account: account)
    contact = create(:contact, account: account)
    create(:contact_inbox, inbox: inbox, contact: contact)
    campaign = BroadcastCampaign.create!(account: account, inbox: inbox, title: 'Test', template: 'Hello')
    BroadcastMessage.create!(broadcast_campaign: campaign, contact: contact, scheduled_at: scheduled_at,
                             status: status)
  end

  describe '#perform' do
    it 'marks processing before delivery and does not send sent entries again' do
      entry = create_broadcast_message
      builder = instance_double(Messages::MessageBuilder, perform: true)
      allow(Messages::MessageBuilder).to receive(:new).and_return(builder)
      allow(builder).to receive(:perform) { expect(entry.reload).to be_processing }

      described_class.perform_now
      expect(entry.reload).to be_sent
      expect { described_class.perform_now }.not_to(change { entry.reload.status })
      expect(Messages::MessageBuilder).to have_received(:new).once
    end

    it 'does not send entries already processing or scheduled in the future' do
      processing = create_broadcast_message(status: 'processing')
      future = create_broadcast_message(scheduled_at: 1.minute.from_now)

      described_class.perform_now

      expect(processing.reload).to be_processing
      expect(future.reload).to be_scheduled
    end

    it 'skips paused campaigns and marks opted out contacts' do
      paused = create_broadcast_message
      paused.broadcast_campaign.update!(status: :paused)
      opted_out = create_broadcast_message
      BroadcastOptOut.create!(account: opted_out.broadcast_campaign.account, contact: opted_out.contact)

      described_class.perform_now

      expect(paused.reload).to be_scheduled
      expect(opted_out.reload).to be_opt_out
    end

    it 'marks a delivery failure as failed' do
      entry = create_broadcast_message
      builder = instance_double(Messages::MessageBuilder)
      allow(Messages::MessageBuilder).to receive(:new).and_return(builder)
      allow(builder).to receive(:perform).and_raise(StandardError, 'send failed')

      described_class.perform_now

      expect(entry.reload).to be_failed
    end
  end
end
