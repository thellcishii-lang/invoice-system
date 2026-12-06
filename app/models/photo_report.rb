class PhotoReport < ApplicationRecord
  belongs_to :tenant
  belongs_to :document
  has_many :photo_report_items, -> { order(:position, :id) },
           dependent: :destroy, inverse_of: :photo_report
  has_many :site_photos, through: :photo_report_items

  validates :layout, inclusion: { in: %w[ grid single ] }

  before_validation :normalize_title

  # 名前は自由なテキストでいつでも書き換えられる。空のときは日付つきの既定表示にする。
  def display_title
    title.presence || "写真報告書（#{(created_at || Time.current).strftime('%Y/%m/%d')}）"
  end

  def single_column?
    layout == "single"
  end

  # 印刷用: 「ここから改ページ」の写真の手前でグループに分ける
  def photo_groups
    groups = [ [] ]
    photo_report_items.includes(site_photo: { image_attachment: :blob }).each_with_index do |item, index|
      groups << [] if index > 0 && item.page_break?
      groups.last << item.site_photo
    end
    groups.reject(&:empty?)
  end

  # 選択された写真（順番つき）で明細を作り直す
  def replace_photos!(photos)
    transaction do
      photo_report_items.destroy_all
      photos.each_with_index do |photo, index|
        photo_report_items.create!(site_photo: photo, position: index)
      end
    end
  end

  private

  def normalize_title
    self.title = title.to_s.strip
  end
end
