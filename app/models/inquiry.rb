# LPの問い合わせフォームからの受付。保存が先、メール通知は後。
# 通知に失敗したら mail_error に残し、運営画面の未通知件数で気づける形にする。
class Inquiry < ApplicationRecord
  validates :name, presence: true, length: { maximum: 100 }
  validates :company, length: { maximum: 200 }
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }, length: { maximum: 255 }
  validates :message, presence: true, length: { maximum: 5000 }
  validates :source, length: { maximum: 200 }

  scope :unnotified, -> { where(notified_at: nil) }

  normalizes :email, with: ->(e) { e.strip.downcase }

  def self.human_attribute_name(attribute, options = {})
    { "name" => "お名前", "company" => "会社名", "email" => "メールアドレス", "message" => "お問い合わせ内容" }[attribute.to_s] || super
  end
end
