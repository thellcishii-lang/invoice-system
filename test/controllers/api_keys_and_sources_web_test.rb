require "test_helper"

class ApiKeysAndSourcesWebTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as(users(:one))
    @tenant = tenants(:one)
  end

  test "cannot issue a key while the api window is off" do
    @tenant.update!(api_enabled: false)
    assert_no_difference "ApiKey.count" do
      post api_keys_path, params: { api_key: { name: "x", scopes: %w[ read ] } }
    end
    assert_redirected_to setting_path
  end

  test "issues an AI connect URL and never shows the plain key" do
    @tenant.update!(api_enabled: true)
    assert_difference [ "ApiKey.count", "ConnectLink.count" ], 1 do
      post api_keys_path, params: { api_key: { name: "自分のAI", scopes: %w[ read write ] } }
    end
    assert_redirected_to setting_path
    assert_match(%r{/connect/[0-9a-f]{64}\z}, flash[:issued_connect_url])
    assert_no_match(/ivk_/, flash[:issued_connect_url])
  end

  test "issues a key via turbo stream and updates the key list in place" do
    @tenant.update!(api_enabled: true)
    assert_difference "ApiKey.count", 1 do
      post api_keys_path, params: { api_key: { name: "自分のAI", scopes: %w[ read ] } },
        headers: { "Accept" => "text/vnd.turbo-stream.html" }
    end
    assert_response :success
    assert_match(/text\/vnd\.turbo-stream\.html/, response.media_type)
    assert_match(/turbo-stream action="replace" target="api_keys"/, response.body)
    assert_match(%r{/connect/[0-9a-f]{64}}, response.body)
    assert_match(/AI連携URLをコピー/, response.body)
    assert_no_match(/ivk_[0-9a-f]{16,}/, response.body)
  end

  test "revokes a key" do
    @tenant.update!(api_enabled: true)
    key, _token = ApiKey.issue(tenant: @tenant, name: "x", scopes: %w[ read ])
    post revoke_api_key_path(key)
    assert key.reload.revoked?
  end

  test "uploads and deletes a source file from the document page" do
    document = @tenant.documents.build(kind: "estimate", client: clients(:one), title: "見積", status: "draft", issue_date: Date.current)
    document.document_lines.build(name: "作業費", quantity: 1, unit_price: 1000, tax_rate: "standard")
    document.save!

    file = fixture_file_upload("note.jpg", "image/jpeg")
    assert_difference "DocumentSource.count", 1 do
      post document_document_sources_path(document), params: { document_source: { file: file } }
    end
    assert_redirected_to document_path(document)

    source = document.document_sources.first
    assert_difference "DocumentSource.count", -1 do
      delete document_document_source_path(document, source)
    end
  end
end
