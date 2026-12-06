# 「この写真で報告書作って」— creates a saved photo report for a site
# (= the root estimate of the given document) from the chosen photos, in
# the order given.
class Api::V1::PhotoReportsController < Api::BaseController
  def create
    return unless require_scope(:write)

    site = root_estimate(current_tenant.documents.find(params.expect(:document_id)))
    photo_ids = Array(params[:photo_ids]).map(&:to_i)
    photos = site.site_photos.where(id: photo_ids).index_by(&:id)
    ordered = photo_ids.filter_map { |id| photos[id] }
    if ordered.empty?
      return render_error("unprocessable", "写真が指定されていません。photo_idsに現場の写真IDを入れてください。", :unprocessable_entity)
    end

    report = site.photo_reports.build(tenant: current_tenant, title: params[:title].presence || "写真報告書",
                                      layout: params[:layout].presence || "grid")
    report.save!
    report.replace_photos!(ordered)
    render json: { photo_report: report_payload(report) }, status: :created
  end

  def show
    return unless require_scope(:read)

    report = current_tenant.photo_reports.find(params.expect(:id))
    render json: { photo_report: report_payload(report) }
  end

  # 名前の自由変更（タイトル・レイアウト）。空のタイトルは日付つきの既定表示になる。
  def update
    return unless require_scope(:write)

    report = current_tenant.photo_reports.find(params.expect(:id))
    report.update!(update_attrs)
    render json: { photo_report: report_payload(report) }
  end

  private

  def update_attrs
    nested = params[:photo_report]
    if nested.is_a?(ActionController::Parameters)
      nested.permit(:title, :layout).to_h
    else
      { title: params[:title], layout: params[:layout] }.compact
    end
  end

  def report_payload(report)
    {
      id: report.id, title: report.display_title, layout: report.layout,
      document_id: report.document_id, photo_count: report.photo_report_items.size,
      photo_ids: report.photo_report_items.map(&:site_photo_id),
      urls: { edit: edit_photo_report_url(report), print: print_photo_report_url(report) },
      created_at: report.created_at
    }
  end

  def root_estimate(document)
    seen = {}
    while document.converted_from_id.present? && !seen[document.id]
      seen[document.id] = true
      parent = current_tenant.documents.find_by(id: document.converted_from_id)
      break unless parent

      document = parent
    end
    document
  end
end
