# frozen_string_literal: true

class BroadcastListener < BaseListener
  OPT_OUT_PATTERN = /\A\s*(STOP|BERHENTI|UNSUBSCRIBE)\s*\z/i

  def message_created(event)
    message = extract_message_and_account(event)[0]
    return unless message.incoming? && OPT_OUT_PATTERN.match?(message.content.to_s)

    contact = message.sender
    return unless contact.is_a?(Contact)

    record_opt_out(message, contact)
    cancel_scheduled_messages(message, contact)
  end

  private

  def record_opt_out(message, contact)
    BroadcastOptOut.find_or_create_by!(account_id: message.account_id, contact_id: contact.id) do |opt_out|
      opt_out.phone_number = contact.phone_number
    end
  end

  def cancel_scheduled_messages(message, contact)
    BroadcastMessage
      .joins(:broadcast_campaign)
      .where(contact_id: contact.id, status: :scheduled, broadcast_campaigns: { account_id: message.account_id })
      .update_all(status: 'opt_out', updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end
end
