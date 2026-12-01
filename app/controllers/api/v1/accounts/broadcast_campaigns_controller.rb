# frozen_string_literal: true

class Api::V1::Accounts::BroadcastCampaignsController < Api::V1::Accounts::BaseController
  before_action :set_campaign, only: %i[show update pause resume cancel messages destroy_message]

  def index
    @campaigns = Current.account.broadcast_campaigns.includes(:inbox, :broadcast_messages).order(created_at: :desc)
    render json: @campaigns.map { |campaign| campaign_presenter.campaign_json(campaign, request.path) }
  end

  def show
    render json: campaign_presenter.campaign_json(@campaign, request.path)
  end

  def create
    @campaign = Current.account.broadcast_campaigns.create!(campaign_params)
    start_date = @campaign.start_date.presence || Time.zone.today
    BroadcastCampaignScheduler.new(@campaign, start_date: start_date).perform
    render json: campaign_presenter.campaign_json(@campaign, request.path), status: :created
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def update
    error = update_error
    return render json: { error: error }, status: :unprocessable_entity if error

    summary = update_campaign
    render json: campaign_presenter.campaign_json(@campaign, request.path).merge(reschedule: summary)
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record.errors.full_messages }, status: :unprocessable_entity
  end

  def pause
    return render json: { error: 'Hanya campaign aktif yang dapat dijeda' }, status: :unprocessable_entity unless @campaign.active?

    @campaign.update!(status: :paused)
    render json: campaign_presenter.campaign_json(@campaign, request.path)
  end

  def resume
    return render json: { error: 'Campaign selesai atau dibatalkan tidak dapat dilanjutkan' }, status: :unprocessable_entity unless @campaign.paused?

    @campaign.update!(status: :active, consecutive_failures: 0)
    render json: campaign_presenter.campaign_json(@campaign, request.path)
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
    render json: campaign_presenter.campaign_json(@campaign.reload, request.path).merge(
      deleted_scheduled: deleted,
      sent: @campaign.broadcast_messages.sent.count
    )
  end

  def destroy_message
    message, summary = delete_scheduled_message
    return render json: { error: 'Pesan sudah terkirim atau sedang diproses, tidak dapat dihapus' }, status: :unprocessable_entity unless message

    render json: campaign_presenter.campaign_json(@campaign.reload, request.path).merge(reschedule: summary)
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
    records = paginated.map { |entry| campaign_presenter.message_json(entry) }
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
                     .order(*build_messages_order)
    scope = scope.where(status: params[:status]) if params[:status].present?
    params[:q].present? ? apply_message_search(scope) : scope
  end

  def campaign_presenter
    @campaign_presenter ||= BroadcastCampaignPresenter.new
  end

  def update_error
    return 'Campaign yang sudah selesai atau dibatalkan tidak dapat diedit' unless @campaign.active? || @campaign.paused?

    return 'Inbox dan tanggal mulai tidak dapat diubah saat campaign berjalan' if immutable_fields_in_params?
  end

  def immutable_fields_in_params?
    params[:broadcast_campaign]&.key?(:inbox_id) || params[:broadcast_campaign]&.key?(:start_date)
  end

  def update_campaign
    schedule_fields = %w[window_start window_end messages_per_window count_mode min_gap_minutes]
    previous_values = @campaign.attributes.slice(*schedule_fields)
    purge_images
    permitted = campaign_params.except(:inbox_id, :start_date, :audience_scope, :images, :remove_image_ids)
    @campaign.update!(permitted)
    @campaign.images.attach(permitted_images) if permitted_images.present?
    return unless schedule_changed?(schedule_fields, previous_values)

    BroadcastCampaignRescheduler.new(@campaign).perform
  end

  def schedule_changed?(schedule_fields, previous_values)
    schedule_fields.any? { |field| previous_values[field].to_s != @campaign.public_send(field).to_s }
  end

  def delete_scheduled_message
    message = @campaign.broadcast_messages.find(params[:message_id])
    summary = nil
    BroadcastMessage.transaction do
      message.with_lock do
        return [nil, nil] unless message.scheduled?

        message.destroy!
      end
      summary = BroadcastCampaignRescheduler.new(@campaign).perform
    end
    [message, summary]
  end

  def build_messages_order
    table = BroadcastMessage.arel_table
    group = Arel::Nodes::Case.new(table[:status])
                             .when('sent').then(0).when('failed').then(0)
                             .when('scheduled').then(1).when('processing').then(1)
                             .else(2).asc
    [group, table[:sent_at].desc.nulls_last, table[:scheduled_at].asc, table[:id].asc]
  end

  def apply_message_search(scope)
    query = "%#{params[:q]}%"
    conditions = 'contacts.name ILIKE ? OR contacts.phone_number ILIKE ? '
    conditions += 'OR broadcast_messages.spun_text ILIKE ?'
    scope.joins(:contact).where(conditions, query, query, query)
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

  def purge_images
    image_ids = params.dig(:broadcast_campaign, :remove_image_ids)
    return if image_ids.blank?

    @campaign.images.attachments.where(id: image_ids).find_each(&:purge)
  end

  def permitted_images
    campaign_params[:images].to_a
  end
end
