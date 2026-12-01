class Api::V1::SitePhotosController < Api::BaseController
  def index
    return unless require_scope(:read)

    site = root_estimate(current_tenant.documents.find(params.expect(:document_id)))
    photos = site.site_photos.includes(:site_photo_folder, image_attachment: :blob)
    render json: {
      site: { document_id: site.id, title: site.title },
      photos: photos.map do |photo|
        {
          id: photo.id, title: photo.title, comment: photo.comment,
          folder: photo.site_photo_folder&.name,
          image_url: photo.image.attached? ? rails_blob_url(photo.image, disposition: "inline") : nil
        }
      end
    }
  end

  private

  # 帳票が変換チェーンの途中（請求書など）でも、現場＝元の見積書に辿る。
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
