# frozen_string_literal: true

class BroadcastCampaignRescheduler
  def initialize(campaign)
    @campaign = campaign
  end

  def perform
    BroadcastMessage.transaction do
      scheduled = @campaign.broadcast_messages.scheduled.order(:scheduled_at, :id).lock.to_a
      start_time = [scheduled.first&.scheduled_at, Time.current].compact.max
      reschedule_messages(scheduled, start_time)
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
      date = schedule_date(start_time, day_offset)
      from, to = window_bounds(date)
      quota = daily_quota
      slot_size = (to - from) / quota
      day = { count: count, from: from, to: to, quota: quota, slot_size: slot_size,
              start_time: start_time, day_offset: day_offset }
      previous = append_day_times(times, day, previous)
      day_offset += 1
    end
    times
  end

  def reschedule_messages(scheduled, start_time)
    schedule_times(scheduled.length, start_time).each_with_index do |scheduled_at, index|
      scheduled[index].with_lock do
        scheduled[index].update!(scheduled_at: scheduled_at) if scheduled[index].scheduled?
      end
    end
  end

  def schedule_date(start_time, day_offset)
    start_time.in_time_zone(inbox_timezone).to_date + day_offset.days
  end

  def window_bounds(date)
    from = date.in_time_zone(inbox_timezone).change(**time_parts(@campaign.window_start))
    to = date.in_time_zone(inbox_timezone).change(**time_parts(@campaign.window_end))
    to += 1.day if to <= from
    [from, to]
  end

  def append_day_times(times, day, previous)
    day[:quota].times do |index|
      break if times.length >= day[:count]

      previous = append_candidate(times, day, index, previous)
    end
    previous
  end

  def append_candidate(times, day, index, previous)
    candidate = day[:from] + (day[:slot_size] * index)
    candidate = [candidate, day[:start_time]].max if day[:day_offset].zero?
    candidate = [candidate, previous + @campaign.min_gap_minutes.minutes].max if previous
    return previous if candidate > day[:to]

    times << candidate.in_time_zone
    times.last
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
