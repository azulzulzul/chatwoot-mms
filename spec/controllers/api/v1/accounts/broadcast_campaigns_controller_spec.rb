# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Broadcast campaigns API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account) }
  let(:campaign) do
    BroadcastCampaign.create!(account: account, inbox: inbox, title: 'Broadcast', template: 'Hello',
                              window_start: '08:00', window_end: '15:30', messages_per_window: 5,
                              min_gap_minutes: 30, count_mode: 'fixed')
  end

  it 'orders sent/failed before scheduled/processing and paginates matching results' do
    contacts = Array.new(3) { |index| create(:contact, account: account, name: "Person #{index}") }
    [3, 1, 2].each_with_index do |day, index|
      status = index == 2 ? 'sent' : 'scheduled'
      BroadcastMessage.create!(broadcast_campaign: campaign, contact: contacts[index],
                               scheduled_at: day.days.from_now, sent_at: (index == 2 ? Time.current : nil),
                               status: status, spun_text: "Message #{index}")
    end

    get "/api/v1/accounts/#{account.id}/broadcast_campaigns/#{campaign.id}/messages",
        params: { page: 1, per_page: 3, q: 'Person' },
        headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body).to include('total' => 3, 'page' => 1, 'per_page' => 3, 'total_pages' => 1)
    expect(response.parsed_body['data'].pluck('contact_name')).to eq(['Person 2', 'Person 1', 'Person 0'])

    get "/api/v1/accounts/#{account.id}/broadcast_campaigns/#{campaign.id}/messages",
        params: { page: 2, per_page: 1, q: 'Message' },
        headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to include('total' => 3, 'page' => 2, 'per_page' => 1, 'total_pages' => 3)
    expect(response.parsed_body['data'].pluck('spun_text')).to eq(['Message 1'])
  end

  it 'sorts sent/failed by sent_at desc nulls last then scheduled/processing by scheduled_at asc' do
    entries = [
      { name: 'Failed No SentAt', status: :failed, scheduled_at: 2.days.ago, sent_at: nil },
      { name: 'Sent Older', status: :sent, scheduled_at: 3.days.ago, sent_at: 2.hours.ago },
      { name: 'Failed Newer', status: :failed, scheduled_at: 3.days.ago, sent_at: 1.hour.ago },
      { name: 'Scheduled Later', status: :scheduled, scheduled_at: 2.days.from_now, sent_at: nil },
      { name: 'Processing Sooner', status: :processing, scheduled_at: 1.day.from_now, sent_at: nil }
    ]
    entries.each do |attrs|
      contact = create(:contact, account: account, name: attrs[:name])
      BroadcastMessage.create!(broadcast_campaign: campaign, contact: contact, **attrs.except(:name))
    end

    get "/api/v1/accounts/#{account.id}/broadcast_campaigns/#{campaign.id}/messages",
        headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body['data'].pluck('contact_name')).to eq(
      ['Failed Newer', 'Sent Older', 'Failed No SentAt', 'Processing Sooner', 'Scheduled Later']
    )

    get "/api/v1/accounts/#{account.id}/broadcast_campaigns/#{campaign.id}/messages",
        params: { status: 'failed' },
        headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['data'].pluck('contact_name')).to eq(['Failed Newer', 'Failed No SentAt'])
  end

  it 'rejects editing a completed campaign and deleting a sent message' do
    contact = create(:contact, account: account)
    message = BroadcastMessage.create!(broadcast_campaign: campaign, contact: contact,
                                       scheduled_at: 1.day.ago, status: :sent)
    campaign.update!(status: :completed)

    patch "/api/v1/accounts/#{account.id}/broadcast_campaigns/#{campaign.id}",
          params: { broadcast_campaign: { title: 'Changed' } },
          headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)

    delete "/api/v1/accounts/#{account.id}/broadcast_campaigns/#{campaign.id}/messages/#{message.id}",
           headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'cancels an active campaign and keeps sent history' do
    contact = create(:contact, account: account)
    BroadcastMessage.create!(broadcast_campaign: campaign, contact: contact,
                             scheduled_at: 1.day.from_now, status: :scheduled)

    post "/api/v1/accounts/#{account.id}/broadcast_campaigns/#{campaign.id}/cancel",
         headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:success)
    expect(campaign.reload).to be_cancelled
    expect(campaign.broadcast_messages.scheduled).to be_empty
  end
end
