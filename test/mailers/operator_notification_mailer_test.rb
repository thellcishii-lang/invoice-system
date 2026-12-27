require "test_helper"

class OperatorNotificationMailerTest < ActionMailer::TestCase
RECIPIENTS = %w[admin@agent-partners.space everyone.s.ishii@gmail.com dxtaro90@gmail.com].freeze

setup do
@application = SignupApplication.create!(
company_name: "通知テスト建設", contact_name: "通知太郎",
email: "notify@example.co.jp", agreed_to_terms: true,
edition: "construction", billing_interval: "yearly"
)
end

test "signup_received is sent to both operator addresses with the application details" do
mail = OperatorNotificationMailer.signup_received(application_id: @application.id)

assert_equal RECIPIENTS, mail.to
assert_equal "申し込み受付：通知テスト建設", mail.subject

body = mail.text_part.body.decoded
assert_match "見積・請求書システム", body
assert_match "申し込み受付", body
assert_match "通知テスト建設", body
assert_match "notify@example.co.jp", body
assert_match "建築版（年払い）", body
assert_match "25,000円（税別）", body
assert_match "JST", body
end

test "payment_completed is sent to both operator addresses with the paid amount" do
mail = OperatorNotificationMailer.payment_completed(application_id: @application.id, amount_total: 27_500)

assert_equal RECIPIENTS, mail.to
assert_equal "決済完了・利用開始：通知テスト建設", mail.subject

body = mail.text_part.body.decoded
assert_match "決済完了・利用開始", body
assert_match "通知テスト建設", body
assert_match "notify@example.co.jp", body
assert_match "建築版（年払い）", body
assert_match "27,500円（税込・決済額）", body
assert_match "JST", body
end

test "test_notification is sent to both operator addresses as a test mail" do
mail = OperatorNotificationMailer.test_notification

assert_equal RECIPIENTS, mail.to
assert_equal "【テスト】見積・請求書システム 運営者通知テスト", mail.subject

body = mail.text_part.body.decoded
assert_match "テスト送信", body
assert_match "見積・請求書システム", body
assert_match "admin@agent-partners.space", body
assert_match "everyone.s.ishii@gmail.com", body
assert_match(/\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2} JST/, body)
end

test "notify helpers enqueue the mail instead of sending immediately" do
assert_enqueued_email_with OperatorNotificationMailer, :signup_received,
args: [ { application_id: @application.id } ] do
OperatorNotificationMailer.notify_signup_received(@application)
end

assert_enqueued_email_with OperatorNotificationMailer, :payment_completed,
args: [ { application_id: @application.id, amount_total: 27_500 } ] do
OperatorNotificationMailer.notify_payment_completed(@application, amount_total: 27_500)
end
end

test "notify helpers never raise, so signup and payment flows are not broken" do
original = OperatorNotificationMailer.method(:signup_received)
OperatorNotificationMailer.define_singleton_method(:signup_received) { |**_args| raise "boom" }
begin
assert_nothing_raised { OperatorNotificationMailer.notify_signup_received(@application) }
ensure
OperatorNotificationMailer.define_singleton_method(:signup_received) { |**args| original.call(**args) }
end
end
end
