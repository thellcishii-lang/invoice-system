require "test_helper"

# AI連携URL（builderと同じ形）: URLを開くと接続一式の本文、続きパスで
# ヘッダー不要のAPI、本文は発行24時間・最初に開いて30分以内だけ。
class ConnectLinkTest < ActionDispatch::IntegrationTest
  setup do
    @tenant = tenants(:one)
    @tenant.update!(api_enabled: true)
    @key, @plain = ApiKey.issue(tenant: @tenant, name: "自分のAI", scopes: %w[ read write ])
    @link, @token = ConnectLink.issue(api_key: @key, plain_api_key: @plain)
  end

  test "opening the connect URL shows status first, then the connection set" do
    get "/connect/#{@token}"
    assert_response :success
    assert_match %r{text/plain}, response.media_type
    body = response.body
    assert body.start_with?("接続できています。見積・請求書システム AI窓口につながりました。")
    assert_includes body, "テナント: 「#{@tenant.name}」"
    assert_includes body, "書類: 全#{@tenant.documents.count}件"
    assert_includes body, "APIベースURL: http://www.example.com/connect/#{@token}"
    assert_includes body, "認証ヘッダーは不要です"
    assert_includes body, "GET http://www.example.com/connect/#{@token}/setup-status"
    assert_includes body, "Authorization: Bearer #{@plain}"
    assert_includes body, "X-AI-Key: #{@plain}"
    assert @link.reload.used_at.present?
  end

  test "the api/v1/connect form shows the same body" do
    get "/api/v1/connect/#{@token}"
    assert_response :success
    assert_includes response.body, "接続できています。"
  end

  test "body can be reopened within 30 minutes of first open" do
    get "/connect/#{@token}"
    assert_response :success
    travel 29.minutes do
      get "/connect/#{@token}"
      assert_response :success
      assert_includes response.body, "接続できています。"
    end
  end

  test "after 30 minutes from first open the body is gone and the plain key is erased" do
    get "/connect/#{@token}"
    assert_response :success
    travel 31.minutes do
      get "/connect/#{@token}"
      assert_response :gone
      assert_includes response.body, "最初に開いてから30分を過ぎている"
      assert_nil @link.reload.plain_api_key
    end
  end

  test "after 24 hours from issuance the body is gone and the plain key is erased" do
    travel 25.hours do
      get "/connect/#{@token}"
      assert_response :gone
      assert_includes response.body, "期限切れです（発行から24時間）"
      assert_nil @link.reload.plain_api_key
    end
  end

  test "unknown or malformed tokens get a plain-text gone body" do
    get "/connect/#{'0' * 64}"
    assert_response :gone
    assert_includes response.body, "見つかりませんでした"

    get "/connect/not-a-token"
    assert_response :gone
  end

  test "continuation paths work without any auth header" do
    get "/connect/#{@token}/setup-status"
    assert_response :success
    body = response.parsed_body
    assert_equal true, body["connected"]
    assert_equal @tenant.name, body.dig("tenant", "name")
    assert_equal @tenant.documents.count, body.dig("counts", "documents")

    get "/connect/#{@token}/ping"
    assert_response :success
    assert_equal true, response.parsed_body["ok"]

    get "/connect/#{@token}/documents"
    assert_response :success
    assert response.parsed_body.key?("documents")

    get "/api/v1/connect/#{@token}/setup-status"
    assert_response :success
    assert_equal true, response.parsed_body["connected"]
  end

  test "continuation paths keep working after the body window closes" do
    get "/connect/#{@token}"
    travel 2.days do
      get "/connect/#{@token}"
      assert_response :gone

      get "/connect/#{@token}/setup-status"
      assert_response :success
      assert_equal true, response.parsed_body["connected"]
      assert_nil @link.reload.plain_api_key
    end
  end

  test "revoking the key stops both the body and the continuation paths" do
    @key.revoke!

    get "/connect/#{@token}"
    assert_response :gone
    assert_includes response.body, "無効化されています"

    get "/connect/#{@token}/setup-status"
    assert_response :unauthorized

    get "/api/v1/ping", headers: { "Authorization" => "Bearer #{@plain}" }
    assert_response :unauthorized
  end

  test "header auth still works, including X-AI-Key" do
    get "/api/v1/setup-status", headers: { "Authorization" => "Bearer #{@plain}" }
    assert_response :success
    assert_equal true, response.parsed_body["connected"]

    get "/api/v1/ping", headers: { "X-AI-Key" => @plain }
    assert_response :success
  end

  test "write via continuation path respects scopes" do
    read_key, read_plain = ApiKey.issue(tenant: @tenant, name: "読むだけ", scopes: %w[ read ])
    _link, read_token = ConnectLink.issue(api_key: read_key, plain_api_key: read_plain)

    post "/connect/#{read_token}/clients", params: { client: { name: "新規" } }, as: :json
    assert_response :forbidden

    post "/connect/#{@token}/clients", params: { client: { name: "連携URL商事" } }, as: :json
    assert_response :created
  end

  test "api window off blocks continuation paths and hides status from the body" do
    @tenant.update!(api_enabled: false)

    get "/connect/#{@token}/setup-status"
    assert_response :forbidden

    get "/connect/#{@token}"
    assert_response :success
    assert_not_includes response.body, "接続できています。"
    assert_includes response.body, "APIベースURL:"
  end
end
