# frozen_string_literal: true

class BroadcastCampaignRescheduler
  def initialize(campaign)
    @campaign = campaign
  end

  def perform
    BroadcastMessage.transaction do
      scheduled = @campaign.broadcast_messages.scheduled.order(:scheduled_at, :id).lock.to_a
      start_time = [scheduled.first&.scheduled_at, Time.current].compact.max
      schedule_times(scheduled.length, start_time).each_with_index do |scheduled_at, index|
        entry = scheduled[index]
        entry.with_lock do
          entry.update!(scheduled_at: scheduled_at) if entry.scheduled?
        end
      end
      remaining = @campaign.broadcast_messages.scheduled.order(scheduled_at: :asc, id: :asc)
      @campaign.update!(status: :completed) if remaining.none?
      { scheduled: remaining.count, sent: @campaign.broadcast_messages.sent.count,
        estimated_finish_at: remaining.maximum(:scheduled_at) }
    end
  end

  private

  def schedule_times(count, start_time)
    times = []
    day_offset = 0
    previous = nil
    while times.length < count
      date = start_time.in_time_zone(inbox_timezone).to_date + day_offset.days
      from = date.in_time_zone(inbox_timezone).change(**time_parts(@campaign.window_start))
      to = date.in_time_zone(inbox_timezone).change(**time_parts(@campaign.window_end))
      to += 1.day if to <= from
      quota = daily_quota
      slot_size = (to - from) / quota
      quota.times do |index|
        break if times.length >= count

        candidate = from + (slot_size * index)
        candidate = [candidate, start_time].max if day_offset.zero?
        candidate = [candidate, previous + @campaign.min_gap_minutes.minutes].max if previous
        next if candidate > to

        times << candidate.in_time_zone
        previous = times.last
      end
      day_offset += 1
    end
    times
  end

  def daily_quota
    max = [@campaign.messages_per_window.to_i, 1].max
    @campaign.count_mode == 'random' ? rand(1..max) : max
  end

  def inbox_timezone
    @campaign.inbox.timezone.presence || 'UTC'
  end

  def time_parts(value)
    hour, minute = value.split(':').map(&:to_i)
    { hour: hour, min: minute }
  end
end
