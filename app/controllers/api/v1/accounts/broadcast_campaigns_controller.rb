# frozen_string_literal: true

class Api::V1::Accounts::BroadcastCampaignsController < Api::V1::Accounts::BaseController
  before_action :set_campaign, only: %i[show update pause resume cancel messages destroy_message]

  def index
    @campaigns = Current.account.broadcast_campaigns.includes(:inbox, :broadcast_messages).order(created_at: :desc)
    render json: @campaigns.map { |campaign| campaign_json(campaign) }
  end

  def show
    render json: campaign_json(@campaign)
  end

  def create
    @campaign = Current.account.broadcast_campaigns.create!(campaign_params)
    start_date = @campaign.start_date.presence || Time.zone.today
    BroadcastCampaignScheduler.new(@campaign, start_date: start_date).perform
    render json: campaign_json(@campaign), status: :created
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def update
    unless @campaign.active? || @campaign.paused?
      return render json: { error: 'Campaign yang sudah selesai atau dibatalkan tidak dapat diedit' }, status: :unprocessable_entity
    end
    if params[:broadcast_campaign]&.key?(:inbox_id) || params[:broadcast_campaign]&.key?(:start_date)
      return render json: { error: 'Inbox dan tanggal mulai tidak dapat diubah saat campaign berjalan' }, status: :unprocessable_entity
    end

    schedule_fields = %w[window_start window_end messages_per_window count_mode min_gap_minutes]
    previous_values = @campaign.attributes.slice(*schedule_fields)
    purge_images
    permitted = campaign_params.except(:inbox_id, :start_date, :audience_scope, :images, :remove_image_ids)
    @campaign.update!(permitted)
    @campaign.images.attach(permitted_images) if permitted_images.present?
    summary = if schedule_fields.any? { |field| previous_values[field].to_s != @campaign.public_send(field).to_s }
                BroadcastCampaignRescheduler.new(@campaign).perform
              end
    render json: campaign_json(@campaign).merge(reschedule: summary)
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def pause
    return render json: { error: 'Hanya campaign aktif yang dapat dijeda' }, status: :unprocessable_entity unless @campaign.active?
    @campaign.update!(status: :paused)
    render json: campaign_json(@campaign)
  end

  def resume
    return render json: { error: 'Campaign selesai atau dibatalkan tidak dapat dilanjutkan' }, status: :unprocessable_entity unless @campaign.paused?
    @campaign.update!(status: :active, consecutive_failures: 0)
    render json: campaign_json(@campaign)
  end

  def cancel
    unless @campaign.active? || @campaign.paused?
      return render json: { error: 'Hanya campaign aktif atau dijeda yang dapat dibatalkan' }, status: :unprocessable_entity
    end

    deleted = 0
    BroadcastCampaign.transaction do
      @campaign.update!(status: :cancelled)
      @campaign.broadcast_messages.scheduled.lock.find_each do |message|
        message.destroy! if message.scheduled?
        deleted += 1 unless message.persisted?
      end
    end
    render json: campaign_json(@campaign.reload).merge(deleted_scheduled: deleted,
                                                        sent: @campaign.broadcast_messages.sent.count)
  end

  def destroy_message
    message = @campaign.broadcast_messages.find(params[:message_id])
    summary = nil
    BroadcastMessage.transaction do
      message.with_lock do
        unless message.scheduled?
          return render json: { error: 'Pesan sudah terkirim atau sedang diproses, tidak dapat dihapus' }, status: :unprocessable_entity
        end
        message.destroy!
      end
      summary = BroadcastCampaignRescheduler.new(@campaign).perform
    end
    render json: campaign_json(@campaign.reload).merge(reschedule: summary)
  rescue ActiveRecord::RecordNotFound
    render json: { error: 'Pesan tidak ditemukan' }, status: :not_found
  end

  def messages
    scope = build_messages_scope
    per_page = (params[:per_page].presence || 25).to_i.clamp(1, 100)
    current_page = (params[:page].presence || 1).to_i.clamp(1, 1_000_000)
    total_count = scope.count
    total_pages = (total_count.to_f / per_page).ceil.clamp(1, 1_000_000)
    paginated = scope.page(current_page).per(per_page)
    records = paginated.map { |entry| serialize_message(entry) }
    render json: { data: records, total: total_count, page: current_page, per_page: per_page, total_pages: total_pages }
  end

  def eligible_count
    inbox = Current.account.inboxes.find_by(id: params[:inbox_id])
    return render json: { count: 0 } unless inbox

    opted_out_ids = BroadcastOptOut.where(account_id: Current.account.id).select(:contact_id)
    scope = inbox.contacts.distinct.where.not(id: opted_out_ids)
    scope = scope.where.not(phone_number: '+123456')
    scope = scope.where('contacts.last_activity_at >= ?', 30.days.ago) if params[:audience_scope] == 'last_30_days'
    render json: { count: scope.count }
  end

  private

  def build_messages_scope
    scope = @campaign.broadcast_messages.includes(:contact)
                     .order(build_messages_order, scheduled_at: :asc, id: :asc)
    scope = scope.where(status: params[:status]) if params[:status].present?
    params[:q].present? ? apply_message_search(scope) : scope
  end

  def build_messages_order
    Arel::Nodes::Case.new(BroadcastMessage.arel_table[:status])
                     .when('scheduled').then(0)
                     .when('processing').then(0)
                     .else(1).asc
  end

  def apply_message_search(scope)
    query = "%#{params[:q]}%"
    conditions = 'contacts.name ILIKE ? OR contacts.phone_number ILIKE ? '
    conditions += 'OR broadcast_messages.spun_text ILIKE ?'
    scope.joins(:contact).where(conditions, query, query, query)
  end

  def serialize_message(entry)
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

  def set_campaign
    @campaign = Current.account.broadcast_campaigns.find(params[:id])
  end

  def campaign_params
    params.require(:broadcast_campaign).permit(
      :inbox_id, :title, :template, :window_start, :window_end,
      :messages_per_window, :min_gap_minutes, :audience_scope, :count_mode,
      :start_date,
      images: [], remove_image_ids: []
    )
  end

  def campaign_json(campaign)
    metrics = campaign_metrics(campaign)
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
      messages_url: "#{request.path}/#{campaign.id}/messages"
    }.merge(metrics)
  end

  def purge_images
    image_ids = params.dig(:broadcast_campaign, :remove_image_ids)
    return if image_ids.blank?

    @campaign.images.attachments.where(id: image_ids).find_each(&:purge)
  end

  def permitted_images
    campaign_params[:images].to_a
  end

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
    days_left = estimated_days_left(last_scheduled, total, sent)
    {
      total: total,
      sent: sent,
      pending: counts['scheduled'].to_i,
      failed: counts['failed'].to_i,
      opt_out: counts['opt_out'].to_i,
      progress: total.zero? ? 0 : (sent * 100.0 / total).round,
      estimated_finish_at: last_scheduled,
      estimated_days_left: days_left
    }
  end

  def estimated_days_left(last_scheduled, total, sent)
    return 0 unless last_scheduled
    return 0 if total.positive? && sent >= total

    [(last_scheduled.to_date - Time.zone.today).to_i, 0].max
  end
end
