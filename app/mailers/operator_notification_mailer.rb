# 運営者向けの申込通知メール。申込受付（Stripe Checkout へ進んだ時点）と
# 決済完了・利用開始（テナント発行時点）の2回、サイトのメールと
# 運営者の個人メール（Gmail）と dxtaro90@gmail.com（2026-12-27 ユーザー指示）へ送る。
# 送信は ApplicationMailer の既定（Zoho SMTP、送信元は INFOMAIL_USER）。
class OperatorNotificationMailer < ApplicationMailer
RECIPIENTS = %w[admin@agent-partners.space everyone.s.ishii@gmail.com dxtaro90@gmail.com].freeze

def signup_received(application_id:)
setup(application_id: application_id, event_label: "申し込み受付")
@occurred_at = @application.created_at
mail to: RECIPIENTS,
subject: "申し込み受付：#{@application.company_name}",
template_name: "operator_notification"
end

# amount_total は Stripe Checkout Session の決済額（円、税込）。不明なら nil。
def payment_completed(application_id:, amount_total: nil)
setup(application_id: application_id, event_label: "決済完了・利用開始")
@occurred_at = @application.updated_at
@amount_total = amount_total
mail to: RECIPIENTS,
subject: "決済完了・利用開始：#{@application.company_name}",
template_name: "operator_notification"
end

# 運営者画面の「テスト通知メールを送信」から送る動作確認用。
# 本物の申込通知と同じ宛先・同じ送信経路（Zoho SMTP）で送る。
def test_notification
@sent_at = Time.current
mail to: RECIPIENTS,
subject: "【テスト】見積・請求書システム 運営者通知テスト",
template_name: "operator_test_notification"
end

# 通知の失敗で申込・決済フローを止めないための入口。
# キュー投入に失敗したらログに残して握りつぶす。
def self.notify_signup_received(application)
signup_received(application_id: application.id).deliver_later
rescue => e
Rails.logger.error("[OperatorNotificationMailer] signup_received enqueue failed for application #{application.id}: #{e.class}: #{e.message}")
nil
end

def self.notify_payment_completed(application, amount_total: nil)
payment_completed(application_id: application.id, amount_total: amount_total).deliver_later
rescue => e
Rails.logger.error("[OperatorNotificationMailer] payment_completed enqueue failed for application #{application.id}: #{e.class}: #{e.message}")
nil
end

private
def setup(application_id:, event_label:)
@application = SignupApplication.find(application_id)
@event_label = event_label
@edition_label = "#{Tenant::EDITION_LABELS.fetch(@application.edition, @application.edition)}版"
@amount_total = nil
end
end
