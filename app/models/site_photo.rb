class SitePhoto < ApplicationRecord
  belongs_to :tenant
  belongs_to :document
  belongs_to :site_photo_folder, optional: true
  has_many :photo_report_items, dependent: :destroy

  has_one_attached :image

  validates :image, presence: true
end
