require "test_helper"

class SitesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @tenant = tenants(:one)
    @tenant.update!(edition: "construction", site_photos_enabled: true)
    sign_in_as(users(:one))
  end

  test "index lists estimates as sites" do
    get sites_path
    assert_response :success
    assert_match ERB::Util.html_escape(documents(:estimate_one).title), response.body
  end

  test "creating a site makes a draft estimate shell that accepts photos" do
    assert_difference "Document.count", 1 do
      post sites_path, params: { site: { title: "新規現場 テスト邸" } }
    end
    document = Document.order(:id).last
    assert document.draft?
    assert_equal "新規現場 テスト邸", document.title
    assert_equal "未設定（現場写真）", document.client.name
    assert document.document_lines.first.text_only?
    assert_redirected_to photos_document_path(document)

    get photos_document_path(document)
    assert_response :success
  end

  test "creating a site for a report redirects to the report picker" do
    post sites_path, params: { site: { title: "報告書用の現場" }, after_create: "new_report" }
    document = Document.order(:id).last
    assert_redirected_to new_photo_report_path(document_id: document.id)
  end

  test "blank site name is rejected" do
    assert_no_difference "Document.count" do
      post sites_path, params: { site: { title: "  " } }
    end
    assert_redirected_to sites_path
  end
end
