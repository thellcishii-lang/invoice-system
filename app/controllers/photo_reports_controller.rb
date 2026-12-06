class PhotoReportsController < ApplicationController
  before_action :require_site_photos_feature
  before_action :set_report, only: %i[ edit update destroy print reorder ]

  # 全現場の報告書一覧（左カラムの「報告書」から入る）
  def index
    @reports = Current.tenant.photo_reports
                             .includes(document: :client, photo_report_items: [])
                             .order(updated_at: :desc, id: :desc)
  end

  # 新規作成：まず帳票（現場）を打ちながら絞って選び、次に写真を順番に選ぶ
  def new
    return unless params[:document_id].present?

    found = Current.tenant.documents.find(params[:document_id])
    @document = root_estimate(found)
    return redirect_to new_photo_report_path, alert: "その帳票は見積書に紐づいていないため、報告書を作れません。" if @document.nil?

    @photos = @document.site_photos.includes(:site_photo_folder, image_attachment: :blob)
    @videos = @document.site_videos.includes(file_attachment: :blob, poster_attachment: :blob)
  end

  # 帳票のあいまい検索（新規作成の現場えらび用）。変換された請求書なども元の見積書に解決する
  def search_documents
    query = params[:q].to_s.strip
    documents = Current.tenant.documents.includes(:client, :converted_from)
    if query.present?
      like = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
      documents = documents.left_joins(:client)
                           .where("documents.title ILIKE :q OR documents.number ILIKE :q OR clients.name ILIKE :q", q: like)
    end
    results = documents.order(updated_at: :desc, id: :desc).limit(20).map do |document|
      root = root_estimate(document)
      { root_id: root&.id, kind_label: document.kind_label, number: document.number,
        title: document.title, client_name: document.client.name,
        selectable: !root.nil?, photo_count: root ? root.site_photos.size : 0 }
    end
    render json: results
  end

  # 写真・動画を選んで作る（report_id があれば、その報告書の写真・動画を選び直す）
  def create
    document = Current.tenant.documents.find(params.expect(:document_id))
    return redirect_to root_path, alert: "現場写真は建築版のオプション機能です。" unless document.estimate?

    media = selected_media(document)
    if media.empty?
      if params[:from_new].present?
        return redirect_to new_photo_report_path(document_id: document.id), alert: "写真または動画を選んでください。"
      end
      return redirect_to photos_document_path(document), alert: "写真または動画を選んでください。"
    end

    report = if params[:report_id].present?
               document.photo_reports.find(params[:report_id])
             else
               document.photo_reports.create!(tenant: Current.tenant)
             end
    report.replace_media!(media)
    redirect_to edit_photo_report_path(report), notice: "報告書に#{media.size}件の写真・動画を入れました。"
  end

  def edit
    @document = @report.document
    @items = @report.photo_report_items.includes(site_photo: { image_attachment: :blob },
                                                 site_video: { file_attachment: :blob, poster_attachment: :blob })
  end

  def update
    attrs = params.expect(photo_report: [ :title, :layout ])
    @report.update!(attrs)
    # 改ページフラグと「外す」は明細ごとにまとめて受け取る（チェックが無い送信と区別するため印つき）
    # 写真・動画どちらも明細IDで指定する
    if params[:page_break_submit].present?
      break_ids = Array(params[:page_break_ids]).map(&:to_i)
      remove_ids = Array(params[:remove_ids]).map(&:to_i)
      PhotoReportItem.transaction do
        @report.photo_report_items.each do |item|
          if remove_ids.include?(item.id)
            item.destroy!
          else
            item.update!(page_break: break_ids.include?(item.id))
          end
        end
        @report.photo_report_items.reload.each_with_index { |item, i| item.update!(position: i) }
      end
    end
    redirect_to edit_photo_report_path(@report), notice: "報告書を保存しました。"
  end

  def destroy
    document = @report.document
    @report.destroy
    redirect_to photo_reports_path, notice: "報告書を削除しました。"
  end

  def print
    @document = @report.document
    @photo_groups = @report.photo_groups
    @report_date = @report.created_at.to_date
    render layout: "print"
  end

  # 報告書の中の写真・動画の並び替え（ドラッグ。明細IDで指定する）
  def reorder
    ids = Array(params[:ids]).map(&:to_i)
    items = @report.photo_report_items.where(id: ids)
    return head :unprocessable_entity unless items.size == @report.photo_report_items.count && ids.size == items.size

    PhotoReportItem.transaction do
      items.each { |item| item.update!(position: ids.index(item.id)) }
    end
    head :ok
  end

  private

  def set_report
    @report = Current.tenant.photo_reports.find(params[:id])
  end

  def require_site_photos_feature
    return if Current.tenant.site_photos_available?

    redirect_to root_path, alert: "現場写真は建築版のオプション機能です。"
  end

  # 報告書に入れる写真・動画をタップした順に返す。
  # media_ids[] は "photo:12" / "video:5" の形。旧来の photo_ids[] にも対応する。
  def selected_media(document)
    entries = Array(params[:media_ids]).filter_map do |entry|
      kind, id = entry.to_s.split(":", 2)
      [ kind.to_sym, id.to_i ] if %w[photo video].include?(kind) && id.to_i > 0
    end
    if entries.empty?
      entries = Array(params[:photo_ids]).map(&:to_i).filter_map { |id| id > 0 ? [ :photo, id ] : nil }
    end
    photos = document.site_photos.where(id: entries.filter_map { |k, id| id if k == :photo }).index_by(&:id)
    videos = document.site_videos.where(id: entries.filter_map { |k, id| id if k == :video }).index_by(&:id)
    entries.filter_map do |kind, id|
      record = kind == :photo ? photos[id] : videos[id]
      [ kind, record ] if record
    end
  end

  # 変換チェーンをたどって現場（見積書）に解決する。見積書にたどり着かなければ nil
  def root_estimate(document)
    current = document
    seen = {}
    while current
      return current if current.estimate?
      break if seen[current.id]

      seen[current.id] = true
      current = current.converted_from
    end
    nil
  end
end
