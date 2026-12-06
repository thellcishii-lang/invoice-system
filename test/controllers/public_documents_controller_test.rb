require "test_helper"

class PublicDocumentsControllerTest < ActionDispatch::IntegrationTest
  test "opens the print view with a valid token without login" do
    document = documents(:invoice_one)

    get public_document_path(document.public_link_token)

    assert_response :success
    assert_match "請求書", response.body
    assert_match document.number, response.body
    assert_match ERB::Util.html_escape(document.client.name), response.body
    assert_match "48,100円", response.body
    # 公開画面には管理画面への導線を出さない
    assert_no_match "帳票の詳細に戻る", response.body
  end

  test "public link shows the estimate photos and videos" do
    tenant = tenants(:one)
    tenant.update!(edition: "construction", site_photos_enabled: true)
    document = documents(:estimate_one)
    photo = document.site_photos.build(tenant: tenant, title: "外壁")
    photo.image.attach(io: File.open(Rails.root.join("test/fixtures/files/note.jpg")), filename: "note.jpg", content_type: "image/jpeg")
    photo.save!
    video = document.site_videos.build(tenant: tenant, title: "基礎工事")
    video.file.attach(io: File.open(Rails.root.join("test/fixtures/files/site-video.mp4")), filename: "site-video.mp4", content_type: "video/mp4")
    video.save!

    get public_document_path(document.public_link_token)

    assert_response :success
    assert_match "現場写真・動画", response.body
    assert_match "基礎工事", response.body
    assert_match "<video", response.body
  end

  test "rejects a tampered token" do
    token = documents(:invoice_one).public_link_token
    tampered = token.dup
    tampered[10] = tampered[10] == "A" ? "B" : "A"

    get public_document_path(tampered)

    assert_response :not_found
  end

  test "rejects an expired token" do
    expired = documents(:invoice_one).signed_id(purpose: Document::PUBLIC_LINK_PURPOSE, expires_in: -1.day)

    get public_document_path(expired)

    assert_response :not_found
  end

  test "rejects a token signed for another purpose" do
    other_purpose = documents(:invoice_one).signed_id(purpose: "something_else", expires_in: 30.days)

    get public_document_path(other_purpose)

    assert_response :not_found
  end
end
