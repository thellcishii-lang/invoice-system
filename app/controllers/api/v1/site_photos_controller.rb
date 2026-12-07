class Api::V1::SitePhotosController < Api::BaseController
  def index
    return unless require_scope(:read)

    site = root_estimate(current_tenant.documents.find(params.expect(:document_id)))
    photos = site.site_photos.includes(:site_photo_folder, image_attachment: :blob)
    render json: {
      site: { document_id: site.id, title: site.title },
      photos: photos.map { |photo| photo_payload(photo) }
    }
  end

  # 現場写真のアップロード。Web画面の SitePhotosController#create と同じ
  # SitePhoto + Active Storage に保存する（圧縮は画面側のJSで行うので、
  # サーバー側の保存パスはWebと共通）。images[] に複数枚、見出し・説明は
  # titles[] / comments[]（images[] と同じ順番）か、1枚のときは
  # title / comment でも受け付ける。
  def create
    return unless require_scope(:write)

    site = root_estimate(current_tenant.documents.find(params.expect(:document_id)))
    unless site.estimate?
      return render_error("unprocessable", "現場写真は見積書に付けます。", :unprocessable_entity)
    end

    images = Array(params[:images]).reject(&:blank?)
    if images.empty?
      return render_error("unprocessable", "写真を追加できませんでした。images[] に画像ファイルを指定してください。", :unprocessable_entity)
    end

    folder = folder_from(site, params[:site_photo_folder_id])
    titles = Array(params[:titles])
    comments = Array(params[:comments])
    created = []
    SitePhoto.transaction do
      images.each_with_index do |image, i|
        photo = site.site_photos.build(tenant: current_tenant, site_photo_folder: folder)
        photo.title = titles[i].presence || (images.size == 1 ? params[:title].presence : nil)
        photo.comment = comments[i].presence || (images.size == 1 ? params[:comment].presence : nil)
        photo.image.attach(image)
        photo.save!
        created << photo
      end
    end
    render json: {
      site: { document_id: site.id, title: site.title },
      photos: created.map { |photo| photo_payload(photo) }
    }, status: :created
  end

  private

  def photo_payload(photo)
    {
      id: photo.id, title: photo.title, comment: photo.comment,
      folder: photo.site_photo_folder&.name,
      image_url: photo.image.attached? ? rails_blob_url(photo.image, disposition: "inline") : nil
    }
  end

  # フォルダは同じ見積書のものだけ許可する（空なら未分類）。Web側と同じ扱い。
  def folder_from(site, folder_id)
    return nil if folder_id.blank?

    site.site_photo_folders.find_by(id: folder_id)
  end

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
