# frozen_string_literal: true

class BroadcastMessageSenderJob < ApplicationJob
  queue_as :low

  def perform
    BroadcastMessage.scheduled.where('scheduled_at <= ?', Time.current).includes(:broadcast_campaign, :contact).find_each do |entry|
      send_entry(entry)
    end
  end

  private

  def send_entry(entry)
    campaign = entry.broadcast_campaign
    return unless campaign.active?
    return unless claim_entry!(entry)

    if BroadcastOptOut.exists?(account_id: campaign.account_id, contact_id: entry.contact_id)
      entry.update!(status: :opt_out)
      return
    end

    deliver_entry(campaign, entry)
  rescue StandardError => e
    handle_failure(campaign, entry, e)
  end

  def claim_entry!(entry)
    entry.with_lock do
      return false unless entry.scheduled?

      entry.update!(status: :processing)
      true
    end
  end

  def deliver_entry(campaign, entry)
    conversation = find_or_create_conversation(campaign, entry)
    spun_text = SpintaxService.new.spin(campaign.template)
    selected_image = campaign.images.sample if campaign.images.attached?
    send_campaign_message(conversation, spun_text, selected_image)
    entry.update!(conversation: conversation, spun_text: spun_text, status: :sent,
                  sent_at: Time.current, sent_image_blob_id: selected_image&.blob_id)
    campaign.update!(consecutive_failures: 0)
  end

  def handle_failure(campaign, entry, error)
    entry.update!(status: :failed, error_message: error.message) if entry&.processing?
    return unless campaign

    campaign.increment!(:consecutive_failures) # rubocop:disable Rails/SkipsModelValidations
    campaign.update!(status: :paused) if campaign.consecutive_failures >= 3
  end

  def send_campaign_message(conversation, spun_text, selected_image)
    params = { content: spun_text, message_type: :outgoing }
    return Messages::MessageBuilder.new(nil, conversation, params).perform unless selected_image

    message = conversation.messages.build(
      account_id: conversation.account_id,
      inbox_id: conversation.inbox_id,
      message_type: :outgoing,
      content: spun_text
    )
    attachment = message.attachments.build(account_id: message.account_id, file_type: :image)
    attachment.file.attach(selected_image.blob)
    message.save!
  end

  def find_or_create_conversation(campaign, entry)
    contact_inbox = campaign.inbox.contact_inboxes.find_by!(contact_id: entry.contact_id)
    conversation = Conversation.where(inbox_id: campaign.inbox_id, contact_inbox_id: contact_inbox.id)
                               .order(last_activity_at: :desc).first
    conversation || Conversation.create!(account_id: campaign.account_id, inbox_id: campaign.inbox_id,
                                         contact_id: entry.contact_id, contact_inbox_id: contact_inbox.id, status: :open)
  end
end
