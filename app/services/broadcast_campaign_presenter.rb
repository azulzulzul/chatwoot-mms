# frozen_string_literal: true

class BroadcastCampaignPresenter
  def campaign_json(campaign, request_path)
    {
      id: campaign.id,
      start_date: campaign.start_date,
      title: campaign.title,
      inbox_id: campaign.inbox_id,
      status: campaign.status,
      template: campaign.template,
      window_start: campaign.window_start,
      window_end: campaign.window_end,
      messages_per_window: campaign.messages_per_window,
      min_gap_minutes: campaign.min_gap_minutes,
      count_mode: campaign.count_mode || 'fixed',
      images: campaign_images_json(campaign),
      daily_quota: campaign.daily_quota,
      messages_url: "#{request_path}/#{campaign.id}/messages"
    }.merge(campaign_metrics(campaign))
  end

  def message_json(entry)
    {
      id: entry.id,
      contact_name: entry.contact.name,
      phone_number: entry.contact.phone_number,
      scheduled_at: entry.scheduled_at,
      sent_at: entry.sent_at,
      status: entry.status,
      spun_text: entry.spun_text,
      sent_image: sent_image_json(entry),
      error_message: entry.error_message
    }
  end

  private

  def campaign_images_json(campaign)
    campaign.images.map do |image|
      {
        id: image.id,
        blob_id: image.blob_id,
        filename: image.filename.to_s,
        byte_size: image.byte_size,
        url: Rails.application.routes.url_helpers.rails_blob_url(image.blob, only_path: true)
      }
    end
  end

  def sent_image_json(entry)
    return unless entry.sent_image_blob

    {
      url: Rails.application.routes.url_helpers.rails_blob_url(entry.sent_image_blob, only_path: true),
      filename: entry.sent_image_blob.filename.to_s
    }
  end

  def campaign_metrics(campaign)
    counts = campaign.broadcast_messages.group(:status).count
    total = counts.values.sum
    sent = counts['sent'].to_i
    last_scheduled = campaign.broadcast_messages.maximum(:scheduled_at)
    {
      total: total,
      sent: sent,
      pending: counts['scheduled'].to_i,
      failed: counts['failed'].to_i,
      opt_out: counts['opt_out'].to_i,
      progress: total.zero? ? 0 : (sent * 100.0 / total).round,
      estimated_finish_at: last_scheduled,
      estimated_days_left: estimated_days_left(last_scheduled, total, sent)
    }
  end

  def estimated_days_left(last_scheduled, total, sent)
    return 0 unless last_scheduled
    return 0 if total.positive? && sent >= total

    [(last_scheduled.to_date - Time.zone.today).to_i, 0].max
  end
end
