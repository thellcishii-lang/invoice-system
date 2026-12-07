require "test_helper"

class DocumentMailerTest < ActionMailer::TestCase
  test "document_email includes kind, number, total and due date, and no public link" do
    document = documents(:invoice_one)
    mail = DocumentMailer.document_email(document: document, recipient_email: "billing@example.co.jp")

    assert_equal [ "billing@example.co.jp" ], mail.to
    assert_equal [ "no-reply@example.com" ], mail.from
    assert_match "請求書", mail.subject
    assert_match document.number, mail.subject

    body = mail.text_part.body.decoded
    assert_match document.client.name, body
    assert_match document.number, body
    assert_match "48,100円", body
    assert_match "2026年11月30日", body
    assert_match "帳票のPDFを添付しています", body
    assert_no_match "/public/documents/", body

    html = mail.html_part.body.decoded
    assert_match "48,100円", html
    assert_match "帳票のPDFを添付しています", html
    assert_no_match "/public/documents/", html
  end

  test "document_email omits the due date for non-invoice documents" do
    document = documents(:estimate_one)
    mail = DocumentMailer.document_email(document: document, recipient_email: "a@example.co.jp")

    assert_match "見積書", mail.subject
    assert_no_match "お支払期限", mail.text_part.body.decoded
  end

  test "document_email attaches the proper PDF" do
    document = documents(:invoice_one)
    mail = DocumentMailer.document_email(document: document, recipient_email: "billing@example.co.jp")

    assert_equal 1, mail.attachments.size
    attachment = mail.attachments.first
    assert_equal "#{document.kind_label}_#{document.number}.pdf", attachment.filename
    assert_equal "application/pdf", attachment.mime_type
    assert attachment.body.decoded.start_with?("%PDF")
  end
end

class DocumentMailerReplyToTest < ActionMailer::TestCase
  test "document_email replies go to the tenant, not the operator" do
    document = documents(:invoice_one)
    mail = DocumentMailer.document_email(document: document, recipient_email: "billing@example.co.jp")
    assert_equal [ document.tenant.email ], mail.reply_to
  end
end

class DocumentMailerTenantSmtpTest < ActionMailer::TestCase
  test "uses the tenant's own SMTP and address when configured" do
    tenant = tenants(:one)
    tenant.update!(smtp_host: "smtp.tenant.example.co.jp", smtp_port: 587,
                   smtp_username: "billing@tenant.example.co.jp",
                   smtp_from_address: "billing@tenant.example.co.jp", smtp_password: "pw1234")
    document = documents(:invoice_one)

    mail = DocumentMailer.document_email(document: document, recipient_email: "c@example.co.jp")

    assert_equal [ "billing@tenant.example.co.jp" ], mail.from
    assert_equal "smtp.tenant.example.co.jp", mail.delivery_method.settings[:address]
    assert_equal "billing@tenant.example.co.jp", mail.delivery_method.settings[:user_name]
  end
end
