require "test_helper"
require "socket"
require "json"

class ScheduledDeliveryTest < ActiveSupport::TestCase
  # 連動APIのスタブHTTPサーバー。リクエストを captured に記録して JSON を返す。
  def with_stub_api(response_body:, status: 200)
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    captured = {}
    thread = Thread.new do
      socket = server.accept
      socket.gets
      headers = {}
      while (line = socket.gets) && line != "\r\n"
        k, v = line.split(": ", 2)
        headers[k.to_s.downcase] = v.to_s.strip
      end
      length = headers["content-length"].to_i
      captured[:body] = length.positive? ? socket.read(length) : ""
      socket.write "HTTP/1.1 #{status} OK\r\nContent-Type: application/json\r\nContent-Length: #{response_body.bytesize}\r\nConnection: close\r\n\r\n#{response_body}"
      socket.close
    end
    old = ENV["HTML_MAIL_API_URL"]
    ENV["HTML_MAIL_API_URL"] = "http://127.0.0.1:#{port}"
    yield captured
  ensure
    ENV["HTML_MAIL_API_URL"] = old
    thread&.join(5)
    server&.close
  end

  setup do
    @tenant = tenants(:one)
    @document = documents(:invoice_one)
  end

  test "executes a due email reservation and marks it sent" do
    reservation = @tenant.scheduled_deliveries.create!(
      document: @document, channel: "email", recipient: "a@example.co.jp",
      scheduled_at: 1.hour.ago
    )

    reservation.execute!

    assert_equal "sent", reservation.status
    assert reservation.sent_at.present?
    assert @document.document_deliveries.where(status: "sent").exists?
  end

  test "linked tenant's reservation is sent through html mail, not the document mailer" do
    @tenant.update!(html_mail_link_key: "hm_test_key")
    reservation = @tenant.scheduled_deliveries.create!(
      document: @document, channel: "email", recipient: "a@example.co.jp",
      scheduled_at: 1.hour.ago
    )

    with_stub_api(response_body: { ok: true }.to_json) do |captured|
      assert_no_difference -> { ActionMailer::Base.deliveries.count } do
        reservation.execute!
      end
      sent = JSON.parse(captured[:body])
      assert_equal "sent", reservation.status
      assert_equal "a@example.co.jp", sent["to"]
      assert_includes sent["subject"], @document.number
      assert_includes sent["body"], "帳票のPDFを添付しています"
      assert_not_includes sent["body"], "/public/documents/"
      assert_includes sent["body"], @document.client.name
    end
  end

  test "linked tenant's reservation fails with the html mail error" do
    @tenant.update!(html_mail_link_key: "hm_test_key")
    reservation = @tenant.scheduled_deliveries.create!(
      document: @document, channel: "email", recipient: "a@example.co.jp",
      scheduled_at: 1.hour.ago
    )

    with_stub_api(response_body: { ok: false, error: "連動キーが正しくありません" }.to_json, status: 401) do
      reservation.execute!
    end

    assert_equal "failed", reservation.status
    assert_match "連動キーが正しくありません", reservation.error_message
  end

  test "marks a fax reservation failed while the fax service is unconfigured" do
    reservation = @tenant.scheduled_deliveries.create!(
      document: @document, channel: "fax", recipient: "03-0000-0000",
      scheduled_at: 1.hour.ago
    )

    reservation.execute!

    assert_equal "failed", reservation.status
    assert_match "FAX送信サービスが未設定", reservation.error_message
  end

  test "cancel only works while pending" do
    reservation = @tenant.scheduled_deliveries.create!(
      document: @document, channel: "email", recipient: "a@example.co.jp",
      scheduled_at: 1.day.from_now
    )

    reservation.cancel!
    assert_equal "cancelled", reservation.status

    reservation.execute!
    assert_equal "cancelled", reservation.status, "取り消した予約は実行されない"
  end

  test "job executes only due pending reservations" do
    due = @tenant.scheduled_deliveries.create!(
      document: @document, channel: "email", recipient: "a@example.co.jp",
      scheduled_at: 1.hour.ago
    )
    future = @tenant.scheduled_deliveries.create!(
      document: @document, channel: "email", recipient: "a@example.co.jp",
      scheduled_at: 1.day.from_now
    )

    ScheduledDeliveriesJob.perform_now

    assert_equal "sent", due.reload.status
    assert_equal "pending", future.reload.status
  end
end
