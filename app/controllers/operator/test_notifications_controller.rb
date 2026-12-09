module Operator
  # 運営者通知メール（申込受付・決済完了）の送信経路を、その場で
  # 確認するためのテスト送信。運営者ログイン必須（BaseController）。
  # 失敗を画面に出すため deliver_later ではなく同期送信する。
  class TestNotificationsController < BaseController
    def create
      OperatorNotificationMailer.test_notification.deliver_now
      redirect_to operator_root_path,
        notice: "テスト通知メールを送信しました（宛先：#{OperatorNotificationMailer::RECIPIENTS.join('、')}）。"
    rescue => e
      Rails.logger.error("[OperatorNotificationMailer] test_notification failed: #{e.class}: #{e.message}")
      redirect_to operator_root_path,
        alert: "テスト通知メールの送信に失敗しました：#{e.class}: #{e.message}"
    end
  end
end
