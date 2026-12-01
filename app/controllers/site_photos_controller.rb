class SitePhotosController < ApplicationController
  before_action :set_document
  before_action :require_site_photos

  def create
    folder = folder_from(params[:site_photo_folder_id])
    created = 0
    Array(params[:images]).each do |image|
      next if image.blank?
      photo = @document.site_photos.build(tenant: Current.tenant, site_photo_folder: folder)
      photo.image.attach(image)
      created += 1 if photo.save
    end
    if created > 0
      redirect_to photos_document_path(@document), notice: "写真を#{created}枚追加しました。"
    else
      redirect_to photos_document_path(@document), alert: "写真を追加できませんでした。画像ファイルを選んでください。"
    end
  end

  # 画像一覧でのドラッグ並び替え（同じ見積書の写真の順番を書き換える）
  def reorder
    ids = Array(params[:ids]).map(&:to_i)
    photos = @document.site_photos.where(id: ids)
    return head :unprocessable_entity unless photos.size == @document.site_photos.count && ids.size == photos.size

    SitePhoto.transaction do
      photos.each { |photo| photo.update!(position: ids.index(photo.id)) }
    end
    head :ok
  end

  def update
    photo = @document.site_photos.find(params[:id])
    photo.title = params.dig(:site_photo, :title)
    photo.comment = params.dig(:site_photo, :comment)
    photo.site_photo_folder = folder_from(params.dig(:site_photo, :site_photo_folder_id))
    photo.save!
    redirect_to photos_document_path(@document), notice: "写真を更新しました。"
  end

  def destroy
    photo = @document.site_photos.find(params[:id])
    photo.destroy
    redirect_to photos_document_path(@document), notice: "写真を削除しました。"
  end

  private

  def set_document
    @document = Current.tenant.documents.find(params[:document_id])
  end

  def require_site_photos
    return if @document.estimate? && Current.tenant.site_photos_available?

    redirect_to @document, alert: "現場写真は建築版のオプション機能です。"
  end

  # フォルダは同じ見積書のものだけ許可する（空なら未分類）
  def folder_from(folder_id)
    return nil if folder_id.blank?

    @document.site_photo_folders.find_by(id: folder_id)
  end
end
