require "test_helper"

class ApiV1Test < ActionDispatch::IntegrationTest
  setup do
    @tenant = tenants(:one)
    @tenant.update!(api_enabled: true)
    @key, @token = ApiKey.issue(tenant: @tenant, name: "テスト", scopes: %w[ read write ])
    @read_key, @read_token = ApiKey.issue(tenant: @tenant, name: "読取専用", scopes: %w[ read ])
  end

  def auth(token = @token)
    { "Authorization" => "Bearer #{token}" }
  end

  def create_estimate(client:, title: "外壁塗装工事", price: 10000)
    @tenant.documents.build(kind: "estimate", client: client, title: title, status: "issued", issue_date: Date.current).tap do |doc|
      doc.document_lines.build(name: "作業費", quantity: 1, unit_price: price, tax_rate: "standard")
      doc.save!
      doc.recalculate_totals!
    end
  end

  test "rejects requests without a key" do
    get api_v1_ping_path
    assert_response :unauthorized
  end

  test "rejects when the api window is disabled" do
    @tenant.update!(api_enabled: false)
    get api_v1_ping_path, headers: auth
    assert_response :forbidden
    assert_equal "api_disabled", response.parsed_body.dig("error", "code")
  end

  test "ping returns the tenant" do
    get api_v1_ping_path, headers: auth
    assert_response :success
    assert_equal @tenant.name, response.parsed_body.dig("tenant", "name")
  end

  test "manual returns the usage guide for a connected AI" do
    get api_v1_manual_path, headers: auth
    assert_response :success
    manual = response.parsed_body["manual"]
    assert_match "AIの作法", manual
    assert_match "下書きまで", manual
    assert_match "GET /api/v1/documents", manual
    assert_match "画像ソフトで背景を抜いたPNG", manual
  end

  test "manual is readable with a read-only key" do
    get api_v1_manual_path, headers: auth(@read_token)
    assert_response :success
    assert_match "AIの作法", response.parsed_body["manual"]
  end

  test "manual rejects requests without a key" do
    get api_v1_manual_path
    assert_response :unauthorized
  end

  test "read-only key cannot write" do
    post api_v1_clients_path, params: { client: { name: "新規" } }, headers: auth(@read_token), as: :json
    assert_response :forbidden
  end

  test "creates and searches clients" do
    post api_v1_clients_path, params: { client: { name: "鈴木工務店", email: "s@example.co.jp" } }, headers: auth, as: :json
    assert_response :created

    get api_v1_clients_path, params: { q: "鈴木" }, headers: auth
    assert_equal [ "鈴木工務店" ], response.parsed_body["clients"].map { |c| c["name"] }
  end

  test "does not expose client contact info through the api" do
    post api_v1_clients_path, params: { client: {
      name: "連絡先あり商事", name_kana: "レンラクサキアリショウジ",
      postal_code: "100-0001", address: "東京都千代田区1-1",
      phone: "03-9999-9999", email: "private@example.co.jp",
      contact_person: "担当者", fax_number: "03-9999-9998",
      payment_terms: "月末締め", registration_number: "T9999999999999"
    } }, headers: auth, as: :json
    assert_response :created
    created = response.parsed_body["client"]
    assert_equal %w[ id name name_kana ].sort, created.keys.sort
    assert_not_includes response.body, "private@example.co.jp"
    assert_not_includes response.body, "03-9999-9999"

    get api_v1_client_path(created["id"]), headers: auth
    assert_response :success
    assert_equal %w[ id name name_kana ].sort, response.parsed_body["client"].keys.sort

    get api_v1_clients_path, params: { q: "連絡先あり" }, headers: auth
    assert_response :success
    assert_equal %w[ id name name_kana ].sort, response.parsed_body["clients"].first.keys.sort
    assert_not_includes response.body, "東京都千代田区"
  end

  test "does not expose client contact info nested in documents" do
    document = create_estimate(client: clients(:one))

    get api_v1_documents_path, headers: auth
    listed = response.parsed_body["documents"].find { |d| d["id"] == document.id }
    assert_equal %w[ id name name_kana ].sort, listed["client"].keys.sort
    assert_not_includes response.body, clients(:one).email
    assert_not_includes response.body, clients(:one).phone
    assert_not_includes response.body, clients(:one).address

    get api_v1_document_path(document), headers: auth
    assert_equal %w[ id name name_kana ].sort, response.parsed_body.dig("document", "client").keys.sort
    assert_not_includes response.body, clients(:one).email
  end

  test "creates a document with only a client id" do
    client = clients(:one)
    post api_v1_documents_path, params: {
      document: { kind: "estimate", client_id: client.id, title: "IDだけ指定の見積",
                  lines: [ { name: "作業費", quantity: 1, unit_price: 5000, tax_rate: "standard" } ] }
    }, headers: auth, as: :json

    assert_response :created
    body = response.parsed_body["document"]
    assert_equal client.id, body.dig("client", "id")
    assert_equal client.name, body.dig("client", "name")
    assert_not_includes response.body, client.email
  end

  test "searches items by name and code" do
    get api_v1_items_path, params: { q: items(:one).code }, headers: auth
    assert_response :success
    assert response.parsed_body["items"].any? { |i| i["code"] == items(:one).code }
  end

  test "read-only key cannot create items" do
    post api_v1_items_path, params: { item: { name: "新規品目", unit_price: 1000 } }, headers: auth(@read_token), as: :json
    assert_response :forbidden
  end

  test "creates an item with an auto-assigned code" do
    post api_v1_items_path, params: { item: { name: "外壁塗装", unit_price: 12000, unit: "㎡", tax_rate: "standard" } }, headers: auth, as: :json
    assert_response :created
    body = response.parsed_body["item"]
    assert_equal "I000003", body["code"]
    assert_equal "外壁塗装", body["name"]
    assert_equal 12000, body["unit_price"]
  end

  test "does not register a duplicate item name" do
    post api_v1_items_path, params: { item: { name: items(:one).name, unit_price: 1000 } }, headers: auth, as: :json
    assert_response :unprocessable_entity
    assert_match items(:one).code, response.parsed_body.dig("error", "message")
    assert_equal 2, @tenant.items.count
  end

  test "bulk-creates items and reports only the failures" do
    post bulk_api_v1_items_path, params: {
      items: [
        { name: "屋根塗装", unit_price: 8000, unit: "㎡" },
        { name: "足場組立", unit_price: 1500, unit: "㎡" },
        { name: "", unit_price: 100 },
        { name: items(:one).name, unit_price: 100 },
        { name: "屋根塗装", unit_price: 9000, unit: "㎡" }
      ]
    }, headers: auth, as: :json

    assert_response :success
    body = response.parsed_body
    assert_equal %w[ I000003 I000004 ], body["items"].map { |i| i["code"] }
    assert_equal [ 2, 3, 4 ], body["failed"].map { |f| f["index"] }
    assert_match items(:one).code, body["failed"].find { |f| f["index"] == 3 }["errors"].join
    # 失敗した品目でコード番号は消費されない
    assert_equal 4, @tenant.items.count
  end

  test "bulk-creates a category tree with nested children and codes" do
    post bulk_api_v1_item_categories_path, params: {
      categories: [
        { name: "材料", children: [ { name: "建材" }, { name: "電材" } ] },
        { name: "", children: [ { name: "子だけ" } ] },
        { name: "工具・金物", children: [ { name: "" } ] }
      ]
    }, headers: auth, as: :json

    assert_response :success
    body = response.parsed_body
    assert_equal [ "材料", "工具・金物" ], body["categories"].map { |c| c["name"] }
    materials = body["categories"].find { |c| c["name"] == "材料" }
    assert_equal "A001", materials["code"]
    assert_equal %w[ 建材 電材 ], materials["children"].map { |c| c["name"] }
    assert_equal %w[ A001-001 A001-002 ], materials["children"].map { |c| c["code"] }
    assert_equal materials["id"], materials["children"].first["parent_id"]
    assert_equal [ 1, 2 ], body["failed"].map { |f| f["index"] }
    tools = body["categories"].find { |c| c["name"] == "工具・金物" }
    assert_equal [ 0 ], body["failed"].select { |f| f["index"] == 2 }.map { |f| f["child_index"] }
    assert_equal 2, @tenant.item_categories.roots.count
  end

  test "read-only key cannot bulk-create categories" do
    post bulk_api_v1_item_categories_path, params: {
      categories: [ { name: "材料" } ]
    }, headers: auth(@read_token), as: :json

    assert_response :forbidden
    assert_equal "insufficient_scope", response.parsed_body.dig("error", "code")
  end

  test "bulk_update assigns categories by item code" do
    post bulk_api_v1_item_categories_path, params: {
      categories: [ { name: "材料", children: [ { name: "建材" } ] } ]
    }, headers: auth, as: :json
    category_id = response.parsed_body["categories"].first["children"].first["id"]

    post bulk_update_api_v1_items_path, params: {
      items: [
        { code: items(:one).code, item_category_id: category_id },
        { code: items(:two).code, item_category_id: category_id }
      ]
    }, headers: auth, as: :json

    assert_response :success
    body = response.parsed_body
    assert_equal 2, body["items"].size
    assert_empty body["failed"]
    assert_equal "材料 ＞ 建材", items(:one).reload.item_category.path_name
    assert_equal "材料 ＞ 建材", body["items"].first["category"]
  end

  test "bulk_update reports unknown codes and other tenants categories" do
    other_category = tenants(:two).item_categories.create!(name: "他社の分類")

    post bulk_update_api_v1_items_path, params: {
      items: [
        { code: "I999999", item_category_id: 1 },
        { code: items(:one).code, item_category_id: other_category.id }
      ]
    }, headers: auth, as: :json

    assert_response :success
    body = response.parsed_body
    assert_empty body["items"]
    assert_equal [ 0, 1 ], body["failed"].map { |f| f["index"] }
    assert_match "見つかりません", body["failed"].first["errors"].join
    assert_match "見つかりません", body["failed"].last["errors"].join
    assert_nil items(:one).reload.item_category
  end

  test "read-only key cannot bulk_update items" do
    post bulk_update_api_v1_items_path, params: {
      items: [ { code: items(:one).code, item_category_id: 1 } ]
    }, headers: auth(@read_token), as: :json

    assert_response :forbidden
    assert_equal "insufficient_scope", response.parsed_body.dig("error", "code")
  end

  test "creates a draft document from lines and computes totals" do
    client = clients(:one)
    post api_v1_documents_path, params: {
      document: { kind: "estimate", client_id: client.id, title: "屋根工事",
                  lines: [ { name: "屋根塗装", quantity: 2, unit_price: 5000, tax_rate: "standard" },
                           { name: "※現地確認済み", text_only: true } ] }
    }, headers: auth, as: :json

    assert_response :created
    body = response.parsed_body["document"]
    assert_equal "draft", body["status"]
    assert_equal 11_000, body["total"]
    assert_equal 2, body["lines"].size
    assert_equal true, body["lines"].last["text_only"]
  end

  test "searches documents by client name" do
    create_estimate(client: clients(:one))
    get api_v1_documents_path, params: { q: clients(:one).name }, headers: auth
    assert_response :success
    assert response.parsed_body["documents"].any? { |d| d["title"] == "外壁塗装工事" }
  end

  test "duplicates a document for another client as a draft" do
    original = create_estimate(client: clients(:one))
    other = @tenant.clients.create!(name: "佐藤様邸")

    post duplicate_api_v1_document_path(original), params: { client_id: other.id }, headers: auth, as: :json

    assert_response :created
    body = response.parsed_body["document"]
    assert_equal "draft", body["status"]
    assert_equal other.id, body.dig("client", "id")
    assert_equal original.total, body["total"]
  end

  test "saves a source file and lists it on the document" do
    document = create_estimate(client: clients(:one))
    file = fixture_file_upload("note.jpg", "image/jpeg")

    post api_v1_document_sources_path(document), params: { file: file }, headers: auth
    assert_response :created
    assert_equal "note.jpg", response.parsed_body.dig("source", "filename")
    assert_equal 1, document.document_sources.count

    get api_v1_document_path(document), headers: auth
    assert_equal 1, response.parsed_body.dig("document", "sources").size
  end

  test "uploads site photos to an estimate through the api" do
    @tenant.update!(edition: "construction", site_photos_enabled: true)
    site = create_estimate(client: clients(:one))
    file1 = fixture_file_upload("note.jpg", "image/jpeg")
    file2 = fixture_file_upload("seal.png", "image/png")

    post api_v1_document_site_photos_path(site),
         params: { images: [ file1, file2 ], titles: [ "外壁", "玄関" ], comments: [ "施工前", "" ] },
         headers: auth
    assert_response :created
    body = response.parsed_body
    assert_equal 2, body["photos"].size
    assert_equal [ "外壁", "玄関" ], body["photos"].map { |p| p["title"] }
    assert_equal "施工前", body["photos"].first["comment"]
    assert body["photos"].all? { |p| p["image_url"].present? }
    assert_equal 2, site.site_photos.count

    get api_v1_document_site_photos_path(site), headers: auth
    assert_equal body["photos"].map { |p| p["id"] }, response.parsed_body["photos"].map { |p| p["id"] }
  end

  test "rejects site photo upload with a read-only key or without images" do
    @tenant.update!(edition: "construction", site_photos_enabled: true)
    site = create_estimate(client: clients(:one))
    file = fixture_file_upload("note.jpg", "image/jpeg")

    post api_v1_document_site_photos_path(site), params: { images: [ file ] }, headers: auth(@read_token)
    assert_response :forbidden

    post api_v1_document_site_photos_path(site), params: {}, headers: auth
    assert_response :unprocessable_entity
    assert_equal "unprocessable", response.parsed_body.dig("error", "code")
  end

  test "creates a photo report from the site photos" do
    @tenant.update!(edition: "construction", site_photos_enabled: true)
    site = create_estimate(client: clients(:one))
    photo = site.site_photos.build(tenant: @tenant, title: "外壁")
    photo.image.attach(io: File.open(Rails.root.join("test/fixtures/files/note.jpg")), filename: "note.jpg", content_type: "image/jpeg")
    photo.save!

    get api_v1_document_site_photos_path(site), headers: auth
    assert_equal [ photo.id ], response.parsed_body["photos"].map { |p| p["id"] }

    post api_v1_photo_reports_path, params: { document_id: site.id, photo_ids: [ photo.id ], title: "完了報告書" }, headers: auth, as: :json
    assert_response :created
    assert_equal "完了報告書", response.parsed_body.dig("photo_report", "title")
    assert_equal 1, response.parsed_body.dig("photo_report", "photo_count")
  end

  test "lists site videos with the limit and remaining count" do
    @tenant.update!(edition: "construction", site_photos_enabled: true)
    site = create_estimate(client: clients(:one))
    video = site.site_videos.build(tenant: @tenant, title: "基礎工事")
    video.file.attach(io: File.open(Rails.root.join("test/fixtures/files/site-video.mp4")), filename: "site-video.mp4", content_type: "video/mp4")
    video.poster.attach(io: File.open(Rails.root.join("test/fixtures/files/note.jpg")), filename: "note.jpg", content_type: "image/jpeg")
    video.save!

    get api_v1_document_site_videos_path(site), headers: auth
    assert_response :success
    assert_equal [ video.id ], response.parsed_body["videos"].map { |v| v["id"] }
    assert_equal 10, response.parsed_body["limit"]
    assert_equal 9, response.parsed_body["remaining"]
    assert_equal "video/mp4", response.parsed_body["videos"].first["content_type"]
    assert response.parsed_body["videos"].first["poster_url"].present?
  end

  test "renames a photo report through the api, blank title falls back to the dated display" do
    @tenant.update!(edition: "construction", site_photos_enabled: true)
    site = create_estimate(client: clients(:one))
    photo = site.site_photos.build(tenant: @tenant, title: "外壁")
    photo.image.attach(io: File.open(Rails.root.join("test/fixtures/files/note.jpg")), filename: "note.jpg", content_type: "image/jpeg")
    photo.save!

    post api_v1_photo_reports_path, params: { document_id: site.id, photo_ids: [ photo.id ], title: "完了報告書" }, headers: auth, as: :json
    report_id = response.parsed_body.dig("photo_report", "id")

    patch api_v1_photo_report_path(report_id), params: { photo_report: { title: "足場解体後の確認" } }, headers: auth, as: :json
    assert_response :success
    assert_equal "足場解体後の確認", response.parsed_body.dig("photo_report", "title")

    patch api_v1_photo_report_path(report_id), params: { title: "" }, headers: auth, as: :json
    assert_response :success
    assert_match(/写真報告書（\d{4}\/\d{2}\/\d{2}）/, response.parsed_body.dig("photo_report", "title"))

    patch api_v1_photo_report_path(report_id), params: { photo_report: { title: "読み取り専用では変えられない" } }, headers: auth(@read_token), as: :json
    assert_response :forbidden
  end

  test "updates a draft's lines but not an issued document's" do
    draft = @tenant.documents.build(kind: "estimate", client: clients(:one), title: "下書き", status: "draft", issue_date: Date.current)
    draft.document_lines.build(name: "旧", quantity: 1, unit_price: 1000, tax_rate: "standard")
    draft.save!

    patch api_v1_document_path(draft), params: {
      document: { lines: [ { name: "新", quantity: 3, unit_price: 2000, tax_rate: "standard" } ] }
    }, headers: auth, as: :json
    assert_response :success
    assert_equal 6_600, response.parsed_body.dig("document", "total")
    assert_equal [ "新" ], draft.document_lines.reload.map(&:name)

    issued = create_estimate(client: clients(:one))
    patch api_v1_document_path(issued), params: { document: { title: "変えられない" } }, headers: auth, as: :json
    assert_response :unprocessable_entity
  end

  test "delivers an issued document by email" do
    client = @tenant.clients.create!(name: "送信先", email: "to@example.co.jp")
    document = create_estimate(client: client)

    post deliver_api_v1_document_path(document), headers: auth, as: :json

    assert_response :success
    # 送信先メールアドレスはレスポンスに出さない（顧客の連絡先は窓口から読めない）。
    assert_nil response.parsed_body["delivered_to"]
    assert_not_includes response.body, "to@example.co.jp"
    assert response.parsed_body["delivery_id"].present?
    assert document.document_deliveries.where(status: "sent").exists?
  end

  test "does not leak other tenants' documents" do
    other_doc = tenants(:two).documents.first
    get api_v1_document_path(other_doc), headers: auth
    assert_response :not_found
  end

  test "issue issues a draft without sending email" do
    draft = @tenant.documents.build(kind: "estimate", client: clients(:one), title: "発行テスト", status: "draft", issue_date: Date.current)
    draft.document_lines.build(name: "作業費", quantity: 1, unit_price: 10000, tax_rate: "standard")
    draft.save!
    draft.recalculate_totals!

    assert_no_difference -> { DocumentDelivery.count } do
      post issue_api_v1_document_path(draft), headers: auth, as: :json
    end
    assert_response :success
    assert_equal "issued", response.parsed_body.dig("document", "status")
    assert_equal "issued", draft.reload.status
    assert_match %r{/api/v1/documents/#{draft.id}\.pdf}, response.parsed_body.dig("document", "urls", "pdf")
  end

  test "issue rejects an already issued document" do
    document = create_estimate(client: clients(:one))

    post issue_api_v1_document_path(document), headers: auth, as: :json

    assert_response :unprocessable_entity
    assert_equal "unprocessable", response.parsed_body.dig("error", "code")
  end

  test "issue requires write scope" do
    draft = @tenant.documents.build(kind: "estimate", client: clients(:one), title: "発行テスト", status: "draft", issue_date: Date.current)
    draft.document_lines.build(name: "作業費", quantity: 1, unit_price: 10000, tax_rate: "standard")
    draft.save!

    post issue_api_v1_document_path(draft), headers: auth(@read_token), as: :json

    assert_response :forbidden
    assert_equal "draft", draft.reload.status
  end

  test "pdf returns the document as PDF bytes" do
    document = create_estimate(client: clients(:one))

    get api_v1_document_path(document, format: :pdf), headers: auth

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_match(/\A%PDF-/, response.body)
  end

  test "deliver rejects an arbitrary recipient address" do
    client = @tenant.clients.create!(name: "登録済み", email: "registered@example.co.jp")
    document = create_estimate(client: client)

    assert_no_difference -> { DocumentDelivery.count } do
      post deliver_api_v1_document_path(document), params: { email: "arbitrary@example.co.jp" }, headers: auth, as: :json
    end
    assert_response :unprocessable_entity
    assert_equal "recipient_not_allowed", response.parsed_body.dig("error", "code")
  end

  test "deliver fails when client has no registered email" do
    client = @tenant.clients.create!(name: "メール未登録")
    document = create_estimate(client: client)

    post deliver_api_v1_document_path(document), headers: auth, as: :json
    assert_response :unprocessable_entity
  end

  test "client creation through api ignores contact info" do
    post api_v1_clients_path, params: { client: { name: "名前だけ商事", email: "sneaky@example.co.jp", phone: "03-0000-0000" } },
         headers: auth, as: :json
    assert_response :created
    client = @tenant.clients.find(response.parsed_body.dig("client", "id"))
    assert_nil client.email
    assert_nil client.phone
  end

  test "pdf works with a read-only key" do
    document = create_estimate(client: clients(:one))

    get api_v1_document_path(document, format: :pdf), headers: auth(@read_token)

    assert_response :success
    assert_equal "application/pdf", response.media_type
  end
end
