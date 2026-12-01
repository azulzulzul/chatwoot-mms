# frozen_string_literal: true

class BroadcastCampaignScheduler
  FREQUENT_MESSAGE_THRESHOLD = 3
  RARE_SHARE = 0.1

  def initialize(campaign, start_date: Time.zone.today)
    @campaign = campaign
    @start_date = start_date
  end

  def perform
    frequent_contacts, rare_contacts = partition_eligible_contacts
    day_offset = 0
    while frequent_contacts.any? || rare_contacts.any?
      current_quota = daily_quota
      @campaign.update(daily_quota: current_quota) if day_offset.zero?
      batch = take_daily_batch(frequent_contacts, rare_contacts, current_quota)
      schedule_batch(batch, @start_date + day_offset.days)
      day_offset += 1
    end

    @campaign.broadcast_messages
  end

  private

  def eligible_contacts_scope
    opted_out_ids = BroadcastOptOut.where(account_id: @campaign.account_id).select(:contact_id)
    contacts = @campaign.inbox.contacts.distinct.where.not(id: opted_out_ids)
    contacts = contacts.where.not(phone_number: '+123456')
    contacts = contacts.where('contacts.last_activity_at >= ?', 30.days.ago) if @campaign.audience_scope == 'last_30_days'
    contacts.where.not(id: @campaign.broadcast_messages.select(:contact_id))
  end

  def partition_eligible_contacts
    scope = eligible_contacts_scope
    incoming_counts = Message.joins(:conversation)
                             .where(conversations: { inbox_id: @campaign.inbox_id }, message_type: :incoming)
                             .where(conversations: { contact_id: scope.select(:id) })
                             .group('conversations.contact_id')
                             .reorder(nil)
                             .count
    contacts = scope.order(last_activity_at: :desc).to_a
    contacts.sort_by! { |contact| [-incoming_counts.fetch(contact.id, 0), -contact.last_activity_at.to_f] }
    contacts.partition { |contact| incoming_counts.fetch(contact.id, 0) >= FREQUENT_MESSAGE_THRESHOLD }
  end

  def take_daily_batch(frequent, rare, quota)
    rare_take = [(quota * RARE_SHARE).round, rare.length].min
    frequent_take = [quota - rare_take, frequent.length].min
    remaining = quota - frequent_take - rare_take
    rare_take += [remaining, rare.length - rare_take].min
    remaining = quota - frequent_take - rare_take
    frequent_take += [remaining, frequent.length - frequent_take].min
    frequent.shift(frequent_take) + rare.shift(rare_take)
  end

  def daily_quota
    max_per_window = @campaign.messages_per_window.to_i.positive? ? @campaign.messages_per_window.to_i : 5
    return rand(1..max_per_window) if @campaign.count_mode == 'random'

    max_per_window
  end

  # rubocop:disable Metrics/AbcSize
  def schedule_batch(contacts, date)
    return if contacts.empty?

    from = date.in_time_zone(inbox_timezone).change(**time_parts(@campaign.window_start))
    to = date.in_time_zone(inbox_timezone).change(**time_parts(@campaign.window_end))
    to += 1.day if to <= from
    slot_size = (to - from) / contacts.length
    previous = nil
    contacts.each_with_index do |contact, index|
      slot_start = from + (slot_size * index)
      slot_end = from + (slot_size * (index + 1))
      low = [slot_start, previous ? previous + @campaign.min_gap_minutes.minutes : slot_start].max
      high = slot_end
      at = low < high ? Time.at(rand(low.to_f..high.to_f)).in_time_zone : slot_start
      previous = at
      @campaign.broadcast_messages.create!(contact: contact, scheduled_at: at)
    end
  end
  # rubocop:enable Metrics/AbcSize

  def inbox_timezone
    @campaign.inbox.timezone.presence || 'UTC'
  end

  def time_parts(value)
    hour, minute = value.split(':').map(&:to_i)
    { hour: hour, min: minute }
  end
end
