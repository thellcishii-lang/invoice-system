class SitePhotoFolder < ApplicationRecord
  belongs_to :tenant
  belongs_to :document
  has_many :site_photos, -> { order(:position, :id) }, dependent: :nullify, inverse_of: :site_photo_folder

  validates :name, presence: true
end
