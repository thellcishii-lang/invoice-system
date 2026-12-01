class PhotoReportItem < ApplicationRecord
  belongs_to :photo_report
  belongs_to :site_photo

  validates :site_photo_id, uniqueness: { scope: :photo_report_id }
end
