class SitePhotoFoldersController < ApplicationController
  before_action :set_document
  before_action :require_site_photos

  def create
    folder = @document.site_photo_folders.build(tenant: Current.tenant, name: params.dig(:site_photo_folder, :name).to_s.strip)
    if folder.save
      redirect_to photos_document_path(@document), notice: "フォルダ「#{folder.name}」を作りました。"
    else
      redirect_to photos_document_path(@document), alert: "フォルダ名を入力してください。"
    end
  end

  def update
    folder = @document.site_photo_folders.find(params[:id])
    if folder.update(name: params.dig(:site_photo_folder, :name).to_s.strip)
      redirect_to photos_document_path(@document), notice: "フォルダ名を変更しました。"
    else
      redirect_to photos_document_path(@document), alert: "フォルダ名を入力してください。"
    end
  end

  def destroy
    folder = @document.site_photo_folders.find(params[:id])
    folder.destroy
    redirect_to photos_document_path(@document), notice: "フォルダを削除しました（写真は未分類に移ります）。"
  end

  private

  def set_document
    @document = Current.tenant.documents.find(params[:document_id])
  end

  def require_site_photos
    return if @document.estimate? && Current.tenant.site_photos_available?

    redirect_to @document, alert: "現場写真は建築版のオプション機能です。"
  end
end
