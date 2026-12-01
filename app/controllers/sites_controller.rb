class SitesController < ApplicationController
  before_action :require_site_photos_feature

  # 現場（＝見積書）の一覧。写真は現場ごとに貯まる
  def index
    @sites = Current.tenant.documents.where(kind: "estimate")
                            .includes(:client, :site_photos, :photo_reports)
                            .order(updated_at: :desc, id: :desc)
  end

  # 新しい現場を作る（件名だけの空の見積書＝下書きとして作り、写真を貯め始める）
  def create
    title = params.dig(:site, :title).to_s.strip
    return redirect_to sites_path, alert: "現場名を入力してください。" if title.blank?

    # 取引先と明細は後から見積の編集で入れる。作成時点では受け皿を用意する
    client = Current.tenant.clients.find_or_create_by!(name: "未設定（現場写真）")
    document = Current.tenant.documents.build(kind: "estimate", title: title, client: client,
                                              status: "draft", issue_date: Date.current)
    document.document_lines.build(name: "※この見積は現場写真から作成されました", text_only: true)
    document.save!
    if params[:after_create] == "new_report"
      redirect_to new_photo_report_path(document_id: document.id), notice: "現場「#{title}」を作りました。"
    else
      redirect_to photos_document_path(document), notice: "現場「#{title}」を作りました。写真を追加できます。"
    end
  end

  private

  def require_site_photos_feature
    return if Current.tenant.site_photos_available?

    redirect_to root_path, alert: "現場写真は建築版のオプション機能です。"
  end
end
