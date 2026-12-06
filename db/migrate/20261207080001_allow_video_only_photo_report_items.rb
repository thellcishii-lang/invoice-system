class AllowVideoOnlyPhotoReportItems < ActiveRecord::Migration[8.1]
  def change
    # 報告書の明細は写真か動画のどちらか一方。動画だけの明細を許す。
    change_column_null :photo_report_items, :site_photo_id, true
  end
end
