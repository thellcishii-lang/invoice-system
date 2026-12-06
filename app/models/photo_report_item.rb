class PhotoReportItem < ApplicationRecord
  belongs_to :photo_report
  belongs_to :site_photo, optional: true
  belongs_to :site_video, optional: true

  validates :site_photo_id, uniqueness: { scope: :photo_report_id }, allow_nil: true
  validates :site_video_id, uniqueness: { scope: :photo_report_id }, allow_nil: true
  validate :exactly_one_media

  # 写真・動画のどちらか一方を返す
  def media
    site_photo || site_video
  end

  def video?
    site_video_id.present?
  end

  def title
    media&.title
  end

  def comment
    media&.comment
  end

  private

  def exactly_one_media
    if site_photo_id.present? == site_video_id.present?
      errors.add(:base, "写真か動画のどちらか一方を指定してください")
    end
  end
end
