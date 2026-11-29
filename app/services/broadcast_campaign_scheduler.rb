# frozen_string_literal: true

class BroadcastCampaignScheduler
  def initialize(campaign, start_date: Time.zone.today)
    @campaign = campaign
    @start_date = start_date
  end

  def perform
    remaining = eligible_contacts
    day_offset = 0
    while remaining.any?
      current_quota = daily_quota
      @campaign.update(daily_quota: current_quota) if day_offset.zero?
      batch = remaining.shift(current_quota)
      schedule_batch(batch, @start_date + day_offset.days)
      day_offset += 1
    end

    @campaign.broadcast_messages
  end

  private

  def eligible_contacts
    opted_out_ids = BroadcastOptOut.where(account_id: @campaign.account_id).select(:contact_id)
    contacts = @campaign.inbox.contacts.where.not(id: opted_out_ids).order(last_activity_at: :desc)
    contacts = contacts.where('contacts.last_activity_at >= ?', 30.days.ago) if @campaign.audience_scope == 'last_30_days'
    contacts.where.not(id: @campaign.broadcast_messages.select(:contact_id)).to_a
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
