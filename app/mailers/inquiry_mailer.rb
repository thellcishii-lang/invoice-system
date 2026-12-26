# LP問い合わせの運営通知と、問い合わせ者への自動返信。
# 送信失敗は呼び出し側（InquiriesController）が Inquiry#mail_error に記録する。
class InquiryMailer < ApplicationMailer
  def notify_operator(inquiry)
    @inquiry = inquiry
    mail to: OperatorNotificationMailer::RECIPIENTS,
         reply_to: inquiry.email,
         subject: "【問い合わせ】見積・請求書システム：#{inquiry.name}様"
  end

  def auto_reply(inquiry)
    @inquiry = inquiry
    mail to: inquiry.email,
         subject: "お問い合わせを受け付けました｜見積・請求書システム"
  end
end
