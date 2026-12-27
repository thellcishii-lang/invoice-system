require "test_helper"

class Operator::TestNotificationsControllerTest < ActionDispatch::IntegrationTest
RECIPIENTS = %w[admin@agent-partners.space everyone.s.ishii@gmail.com dxtaro90@gmail.com].freeze

setup do
OperatorAccount.create!(email: "op@example.co.jp", password: "password123")
ActionMailer::Base.deliveries.clear
end

def sign_in_operator
post operator_session_path, params: { email: "op@example.co.jp", password: "password123" }
end

test "test notification requires operator login and sends nothing" do
post operator_test_notification_path
assert_redirected_to new_operator_session_path
assert_empty ActionMailer::Base.deliveries
end

test "operator can send a test notification to both operator addresses" do
sign_in_operator
post operator_test_notification_path
assert_redirected_to operator_root_path
assert_match "テスト通知メールを送信しました", flash[:notice]

assert_equal 1, ActionMailer::Base.deliveries.size
mail = ActionMailer::Base.deliveries.last
assert_equal RECIPIENTS, mail.to
assert_equal "\u3010テスト\u3011見積・請求書システム 運営者通知テスト", mail.subject
end

test "dashboard shows the test notification button" do
sign_in_operator
get operator_root_path
assert_response :success
assert_includes response.body, "テスト通知メールを送信"
end

test "delivery failure is shown on screen instead of raising" do
sign_in_operator
original = OperatorNotificationMailer.method(:test_notification)
OperatorNotificationMailer.define_singleton_method(:test_notification) { raise "smtp boom" }
begin
post operator_test_notification_path
ensure
OperatorNotificationMailer.define_singleton_method(:test_notification) { original.call }
end
assert_redirected_to operator_root_path
assert_match "送信に失敗しました", flash[:alert]
assert_match "smtp boom", flash[:alert]
end
end
