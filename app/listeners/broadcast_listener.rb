class BroadcastListener < BaseListener
  OPT_OUT_PATTERN = /\A\s*(STOP|BERHENTI|UNSUBSCRIBE)\s*\z/i

  def message_created(event)
    message = extract_message_and_account(event)[0]
    return unless message.incoming? && OPT_OUT_PATTERN.match?(message.content.to_s)

    contact = message.sender
    return unless contact.is_a?(Contact)

    BroadcastOptOut.find_or_create_by!(account_id: message.account_id, contact_id: contact.id) do |opt_out|
      opt_out.phone_number = contact.phone_number
    end
    BroadcastMessage.joins(:broadcast_campaign).where(contact_id: contact.id, status: :scheduled,
                                                       broadcast_campaigns: { account_id: message.account_id }).update_all(status: 'opt_out', updated_at: Time.current)
  end
end
