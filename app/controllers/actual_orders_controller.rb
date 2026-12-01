class ActualOrdersController < ApplicationController
  before_action :require_actual_orders_feature
  before_action :set_document, only: %i[ show update ]

  # 現場（＝見積書）の一覧。各現場の収支（請求額 − 発注実績）を並べる。
  def index
    @sites = Current.tenant.documents.where(kind: "estimate")
                           .includes(:client, document_lines: :actual_order)
                           .order(updated_at: :desc, id: :desc)
  end

  # 現場ごとの発注記録。行ごとに発注先と発注金額を入れる。
  def show
    @lines = @document.document_lines.includes(:actual_order)
    @clients = Current.tenant.clients.order(:name, :id)
  end

  def update
    ActualOrder.transaction do
      params.fetch(:orders, {}).each do |line_id, attrs|
        line = @document.document_lines.find_by(id: line_id)
        next if line.nil? || line.text_only?

        vendor = attrs[:vendor_id].present? ? Current.tenant.clients.find_by(id: attrs[:vendor_id]) : nil
        record = line.actual_order || line.build_actual_order(tenant: Current.tenant)
        record.vendor = vendor
        record.amount = parse_amount(attrs[:amount])
        record.save!
      end
    end
    redirect_to actual_order_path(@document), notice: "発注管理を保存しました。"
  rescue ActiveRecord::RecordInvalid => e
    redirect_to actual_order_path(@document), alert: "保存できませんでした（#{e.record.errors.full_messages.join('、')}）"
  end

  private

  def set_document
    @document = Current.tenant.documents.where(kind: "estimate").find(params[:document_id])
  end

  # 「12,000」「１２０００」なども受け付ける。空欄は未入力（nil）。
  def parse_amount(raw)
    digits = raw.to_s.tr("０-９", "0-9").gsub(/[^0-9-]/, "")
    return nil if digits.blank? || digits == "-"

    digits.to_i
  end

  def require_actual_orders_feature
    return if Current.tenant.site_photos_available?

    redirect_to root_path, alert: "発注管理は建築版のオプション機能です。"
  end
end
