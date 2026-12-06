# 現場動画（建築版・現場写真オプションの内側）。
# 写真と同じく見積書＝現場に紐づく。動画ファイル本体と、ブラウザ側で
# 切り出した代表フレーム（poster）を ActiveStorage で持つ。
# 保存先は現場写真と同じサービス（本番は R2）。R2 未設定の本番では
# アップロード自体を止める（SiteVideo.storage_ready? を参照）。
class SiteVideo < ApplicationRecord
  belongs_to :tenant
  belongs_to :document
  has_many :photo_report_items, dependent: :destroy

  has_one_attached :file
  has_one_attached :poster

  MAX_FILE_SIZE = 500.megabytes
  ALLOWED_CONTENT_TYPES = %w[
    video/mp4 video/quicktime video/webm video/x-m4v video/3gpp video/x-msvideo
  ].freeze

  validates :file, presence: true
  validate :file_must_be_video

  # 本番で R2 の環境変数が無ければ動画アップロードは「設定待ち」とする。
  # （開発・テストではローカル保存で動かす）
  def self.storage_ready?
    return true unless Rails.env.production?

    ENV["R2_BUCKET"].present?
  end

  # 代表フレームがあればそれを、無ければ動画そのものを一覧の見た目にする。
  def poster_attached?
    poster.attached?
  end

  private

  def file_must_be_video
    return if file.blank?

    unless file.content_type.in?(ALLOWED_CONTENT_TYPES)
      errors.add(:file, "は動画ファイル（mp4 / mov / webm など）を選んでください")
    end
    if file.byte_size > MAX_FILE_SIZE
      errors.add(:file, "は500MB以下の動画にしてください")
    end
  end
end
