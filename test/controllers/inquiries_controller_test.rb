require "test_helper"

class InquiriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    ActionMailer::Base.deliveries.clear
  end

  test "問い合わせを保存し、運営通知と自動返信を送る" do
    assert_difference "Inquiry.count", 1 do
      post inquiries_path,
           params: { name: "山田太郎", company: "山田製作所", email: "yamada@example.com",
                     message: "料金について教えてください", source: "/construction/" },
           headers: { "Origin" => "https://invoice-system-lp.onrender.com" },
           as: :json
    end
    assert_response :created
    assert_equal "https://invoice-system-lp.onrender.com", response.headers["Access-Control-Allow-Origin"]

    inquiry = Inquiry.last
    assert inquiry.notified_at.present?
    assert_nil inquiry.mail_error

    assert_equal 2, ActionMailer::Base.deliveries.size
    notify, auto_reply = ActionMailer::Base.deliveries
    assert_equal OperatorNotificationMailer::RECIPIENTS.sort, notify.to.sort
    assert_equal [ "yamada@example.com" ], auto_reply.to
  end

  test "必須項目が欠けたら保存せず422" do
    assert_no_difference "Inquiry.count" do
      post inquiries_path, params: { name: "", email: "bad", message: "" }, as: :json
    end
    assert_response :unprocessable_entity
  end

  test "ハニーポット入力は保存せず成功を装う" do
    assert_no_difference "Inquiry.count" do
      post inquiries_path,
           params: { name: "bot", email: "bot@example.com", message: "spam", website: "http://spam.example" },
           as: :json
    end
    assert_response :ok
  end

  test "CORSプリフライトに応答する" do
    process :options, inquiries_path,
            headers: { "Origin" => "https://invoice-system-lp.onrender.com",
                       "Access-Control-Request-Method" => "POST" }
    assert_response :ok
    assert_equal "https://invoice-system-lp.onrender.com", response.headers["Access-Control-Allow-Origin"]
  end

  test "許可外オリジンにはCORSヘッダーを付けない" do
    post inquiries_path,
         params: { name: "山田太郎", email: "yamada@example.com", message: "質問です" },
         headers: { "Origin" => "https://evil.example" },
         as: :json
    assert_response :created
    assert_nil response.headers["Access-Control-Allow-Origin"]
  end

  test "メール送信に失敗しても保存され、未通知として残る" do
    original = InquiryMailer.method(:notify_operator)
    InquiryMailer.define_singleton_method(:notify_operator) { |*| raise "SMTP down" }
    begin
      post inquiries_path,
           params: { name: "山田太郎", email: "yamada@example.com", message: "質問です" },
           as: :json
    ensure
      InquiryMailer.define_singleton_method(:notify_operator, original)
    end
    assert_response :created
    inquiry = Inquiry.last
    assert_nil inquiry.notified_at
    assert_includes inquiry.mail_error, "SMTP down"
    assert_equal 1, Inquiry.unnotified.count
  end
end
