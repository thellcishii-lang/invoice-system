require "test_helper"

class DocumentsControllerTest < ActionDispatch::IntegrationTest
  test "redirects to login when unauthenticated" do
    get documents_path

    assert_redirected_to new_session_path
  end

  test "index shows only own tenant documents" do
    sign_in_as(users(:one))

    get documents_path

    assert_response :success
    assert_match documents(:invoice_one).number, response.body
    assert_no_match ERB::Util.html_escape(documents(:invoice_two).number), response.body
    assert_no_match ERB::Util.html_escape(clients(:two).name), response.body
  end

  test "index filters by kind" do
    sign_in_as(users(:one))

    get documents_path(kind: "invoice")

    assert_response :success
    assert_match ERB::Util.html_escape(documents(:invoice_one).title), response.body
    assert_no_match ERB::Util.html_escape(documents(:estimate_one).title), response.body
  end

  test "new estimate defaults the validity date to 30 days after issue" do
    sign_in_as(users(:one))

    get new_document_path(kind: "estimate")

    assert_response :success
    assert_select "input[name='document[due_date]'][value=?]", (Date.current + 30.days).strftime("%Y-%m-%d")
    assert_match "見積有効期限", response.body
  end

  test "new invoice does not default the due date" do
    sign_in_as(users(:one))

    get new_document_path(kind: "invoice")

    assert_response :success
    assert_select "input[name='document[due_date]']" do |elements|
      assert_nil elements.first["value"]
    end
    assert_match "お支払期限", response.body
  end

  test "new renders the form with a line row and item options" do
    sign_in_as(users(:one))

    get new_document_path(kind: "invoice")

    assert_response :success
    assert_match "document_lines", response.body
    assert_match ERB::Util.html_escape(items(:one).name), response.body
  end

  test "new renders the two line buttons and no text-only checkbox" do
    sign_in_as(users(:one))

    get new_document_path(kind: "estimate")

    assert_response :success
    assert_match "＋ 明細を追加", response.body
    assert_match "＋ テキスト行", response.body
    assert_match 'data-document-lines-target="textTemplate"', response.body
    assert_no_match "文字だけの行", response.body
  end

  test "new renders the category picker with the category tree" do
    sign_in_as(users(:one))
    root = ItemCategory.create!(tenant: tenants(:one), name: "材料")
    ItemCategory.create!(tenant: tenants(:one), name: "建材", parent: root)

    get new_document_path(kind: "estimate")

    assert_response :success
    assert_match "品目マスタ ▾", response.body
    assert_match "category-picker", response.body
    assert_match "材料", response.body
    assert_match "建材", response.body
  end

  test "creates a document with a text-only line that does not affect totals" do
    sign_in_as(users(:one))

    assert_difference("Document.count", 1) do
      post documents_path, params: { document: {
        kind: "estimate",
        client_id: clients(:one).id,
        issue_date: "2026-12-07",
        title: "見出しテスト",
        document_lines_attributes: [
          { name: "【工事一式】", text_only: "true" },
          { name: "作業費", quantity: 1, unit_price: 1000, tax_rate: "standard" }
        ]
      } }
    end

    document = Document.order(:id).last
    heading = document.document_lines.find { |line| line.name == "【工事一式】" }
    assert heading.text_only?
    assert_equal 0, heading.amount
    assert_equal 1000, document.subtotal
    assert_equal 1100, document.total
  end

  test "show renders lines, totals and tax breakdown" do
    sign_in_as(users(:one))

    get document_path(documents(:invoice_one))

    assert_response :success
    assert_match "システム利用料", response.body
    assert_match "新聞購読料", response.body
    assert_match "48,100円", response.body
    assert_match "領収書に変換", response.body
  end

  test "edit renders the form with existing lines" do
    sign_in_as(users(:one))

    get edit_document_path(documents(:invoice_one))

    assert_response :success
    assert_match "システム利用料", response.body
  end

  test "creates a document with lines, an assigned number and computed totals" do
    sign_in_as(users(:one))

    assert_difference("Document.count", 1) do
      post documents_path, params: { document: {
        kind: "invoice",
        client_id: clients(:one).id,
        issue_date: "2026-11-05",
        title: "テスト請求",
        status: "draft",
        document_lines_attributes: [
          { name: "作業費", quantity: 1, unit_price: 10000, tax_rate: "standard" }
        ]
      } }
    end

    document = Document.order(:id).last
    assert_redirected_to document_path(document)
    assert_equal tenants(:one), document.tenant
    assert_equal "202611-001", document.number
    assert_equal 10000, document.subtotal
    assert_equal 1000, document.tax_amount
    assert_equal 11000, document.total
    assert_equal 10000, document.document_lines.first.amount
  end

  test "create always saves as a draft even if a status is posted" do
    sign_in_as(users(:one))

    post documents_path, params: { document: {
      kind: "estimate", client_id: clients(:one).id, issue_date: "2026-11-06",
      title: "下書きテスト", status: "issued",
      document_lines_attributes: [ { name: "作業費", quantity: 1, unit_price: 1000, tax_rate: "standard" } ]
    } }

    assert_equal "draft", Document.order(:id).last.status
  end

  test "create with the issue button saves as issued" do
    sign_in_as(users(:one))

    post documents_path, params: { commit_action: "issue", document: {
      kind: "estimate", client_id: clients(:one).id, issue_date: "2026-11-06",
      title: "すぐ発行する見積",
      document_lines_attributes: [ { name: "作業費", quantity: 1, unit_price: 1000, tax_rate: "standard" } ]
    } }

    document = Document.order(:id).last
    assert_equal "issued", document.status
    assert_redirected_to document_path(document)
  end

  test "create with after_save=list returns to the index (leave-guard save)" do
    sign_in_as(users(:one))

    post documents_path, params: { commit_action: "draft", after_save: "list", document: {
      kind: "estimate", client_id: clients(:one).id, issue_date: "2026-11-06",
      title: "下書きで一覧へ",
      document_lines_attributes: [ { name: "作業費", quantity: 1, unit_price: 1000, tax_rate: "standard" } ]
    } }

    assert_equal "draft", Document.order(:id).last.status
    assert_redirected_to documents_path(kind: "estimate")
  end

  test "updating a draft with the issue button issues it" do
    sign_in_as(users(:one))
    draft = build_document(status: "draft")
    line = draft.document_lines.first

    patch document_path(draft), params: { commit_action: "issue", document: {
      title: "発行する下書き",
      document_lines_attributes: [
        { id: line.id, name: line.name, quantity: 1, unit_price: 3000, tax_rate: "standard" }
      ]
    } }

    assert_redirected_to document_path(draft)
    draft.reload
    assert_equal "issued", draft.status
    assert_equal "発行する下書き", draft.title
  end

  test "index hides drafts by default and scope=drafts lists only drafts" do
    sign_in_as(users(:one))
    draft = build_document(status: "draft")
    draft.update!(title: "下書きの請求書")

    get documents_path(kind: "invoice")
    assert_response :success
    assert_no_match "下書きの請求書", response.body

    get documents_path(kind: "invoice", scope: "drafts")
    assert_response :success
    assert_match "下書きの請求書", response.body
    assert_no_match documents(:invoice_one).title, response.body
  end

  test "creates a document from an item picker selection" do
    sign_in_as(users(:one))

    post documents_path, params: { document: {
      kind: "estimate",
      client_id: clients(:one).id,
      issue_date: "2026-11-05",
      document_lines_attributes: [
        { item_id: items(:one).id, name: items(:one).name, quantity: 2, unit: "月", unit_price: items(:one).unit_price, tax_rate: "standard" }
      ]
    } }

    document = Document.order(:id).last
    assert_redirected_to document_path(document)
    assert_equal items(:one), document.document_lines.first.item
    assert_equal 79600, document.subtotal
  end

  test "cannot create a document for another tenant's client" do
    sign_in_as(users(:one))

    assert_no_difference("Document.count") do
      post documents_path, params: { document: {
        kind: "invoice",
        client_id: clients(:two).id,
        issue_date: "2026-11-05",
        document_lines_attributes: [
          { name: "作業費", quantity: 1, unit_price: 10000, tax_rate: "standard" }
        ]
      } }
    end

    assert_response :unprocessable_entity
  end

  test "cannot show another tenant's document" do
    sign_in_as(users(:one))

    get document_path(documents(:invoice_two))

    assert_response :not_found
  end

  test "cannot edit another tenant's document" do
    sign_in_as(users(:one))

    get edit_document_path(documents(:invoice_two))

    assert_response :not_found
  end

  test "cannot update another tenant's document" do
    sign_in_as(users(:one))

    patch document_path(documents(:invoice_two)), params: { document: { title: "乗っ取り" } }

    assert_response :not_found
    assert_equal "工事代金", documents(:invoice_two).reload.title
  end

  test "cannot destroy another tenant's document" do
    sign_in_as(users(:one))

    assert_no_difference("Document.count") do
      delete document_path(documents(:invoice_two))
    end

    assert_response :not_found
    assert Document.exists?(documents(:invoice_two).id)
  end

  test "cannot print another tenant's document" do
    sign_in_as(users(:one))

    get print_document_path(documents(:invoice_two))

    assert_response :not_found
  end

  test "updates own document and recomputes totals" do
    sign_in_as(users(:one))
    document = documents(:invoice_one)
    line = document_lines(:invoice_line_standard)

    patch document_path(document), params: { document: {
      title: "変更後の件名",
      document_lines_attributes: [
        { id: line.id, name: line.name, quantity: 1, unit: "月", unit_price: 20000, tax_rate: "standard" }
      ]
    } }

    assert_redirected_to document_path(document)
    document.reload
    assert_equal "変更後の件名", document.title
    assert_equal "invoice", document.kind
    # 標準 20000 + 税2000、軽減 4000 + 税320（未指定の明細は残る）
    assert_equal 24000, document.subtotal
    assert_equal 2320, document.tax_amount
    assert_equal 26320, document.total
  end

  test "destroys own document" do
    sign_in_as(users(:one))

    assert_difference("Document.count", -1) do
      delete document_path(documents(:estimate_one))
    end

    assert_redirected_to documents_path(kind: "estimate")
  end

  test "duplicates a document via POST" do
    sign_in_as(users(:one))
    original = documents(:invoice_one)

    assert_difference("Document.count", 1) do
      post duplicate_document_path(original)
    end

    copy = Document.order(:id).last
    assert_redirected_to edit_document_path(copy)
    assert_equal original.kind, copy.kind
    assert_not_equal original.number, copy.number
    assert_equal "draft", copy.status
    assert_equal original.total, copy.total
    assert_equal original.document_lines.count, copy.document_lines.count
    assert_empty copy.payments
    # 支払期限は発行日からの日数を引き継ぐ
    assert_equal (original.due_date - original.issue_date).to_i, (copy.due_date - copy.issue_date).to_i
  end

  test "converting an estimate to an order makes it a received order" do
    sign_in_as(users(:one))

    post convert_document_path(documents(:estimate_one), target_kind: "order")

    order = Document.order(:id).last
    assert_equal "order", order.kind_value
    assert_equal "received", order.order_type
  end

  test "a placed order cannot be converted to delivery or invoice" do
    sign_in_as(users(:one))
    order = tenants(:one).documents.build(kind: "order", client: clients(:one),
      issue_date: "2026-11-06", title: "業者への発注", status: "issued", order_type: "placed")
    order.document_lines.build(name: "外注費", quantity: 1, unit_price: 5000, tax_rate: "standard")
    order.save!

    assert_empty order.convertible_kinds
    post convert_document_path(order, target_kind: "delivery")
    assert_redirected_to document_path(order)
    assert_equal "その変換はできません。", flash[:alert]
  end

  test "print of a received order addresses the tenant and is issued by the client" do
    sign_in_as(users(:one))
    order = tenants(:one).documents.build(kind: "order", client: clients(:one),
      issue_date: "2026-11-06", title: "受注した発注", status: "issued", order_type: "received")
    order.document_lines.build(name: "作業費", quantity: 1, unit_price: 5000, tax_rate: "standard")
    order.save!
    order.recalculate_totals!

    get print_document_path(order)

    assert_response :success
    assert_match "下記内容で発注します", response.body
    assert_match "#{ERB::Util.html_escape(tenants(:one).name)} 御中", response.body
    assert_match "発注日", response.body
    assert_match clients(:one).phone, response.body
  end

  test "order_type is saved only for orders" do
    sign_in_as(users(:one))

    post documents_path, params: { document: {
      kind: "invoice", client_id: clients(:one).id, issue_date: "2026-11-06",
      title: "区分を持たない請求", order_type: "placed",
      document_lines_attributes: [ { name: "作業費", quantity: 1, unit_price: 1000, tax_rate: "standard" } ]
    } }

    assert_nil Document.order(:id).last.order_type
  end

  test "creates an order document and converts estimate to order to delivery" do
    sign_in_as(users(:one))

    assert_difference("Document.count", 1) do
      post documents_path, params: { document: {
        kind: "order", client_id: clients(:one).id, issue_date: "2026-11-23", due_date: "2026-12-10",
        document_lines_attributes: { "0" => { name: "部品一式", quantity: 1, unit_price: 50000, tax_rate: "standard" } }
      } }
    end
    order = Document.order(:id).last
    assert order.purchase_order?
    assert_equal "発注書", order.kind_label

    converted = documents(:estimate_one).convert_to("order")
    assert converted.purchase_order?
    delivered = converted.convert_to("delivery")
    assert delivered.delivery?
  end

  test "order print shows the order band labels and delivery deadline" do
    sign_in_as(users(:one))
    order = tenants(:one).documents.build(
      kind: "order", client: clients(:one), issue_date: Date.new(2026, 11, 23),
      due_date: Date.new(2026, 12, 10), title: "部品発注"
    )
    order.document_lines.build(name: "部品一式", quantity: 1, unit_price: 50000, tax_rate: "standard", position: 1)
    order.save!
    order.recalculate_totals!

    get print_document_path(order)

    assert_response :success
    assert_match "発注書", response.body
    assert_match "発注金額", response.body
    assert_match "納期", response.body
  end

  test "print pads the items table with blank rows up to eleven lines" do
    sign_in_as(users(:one))
    tenant = tenants(:one)
    estimate = tenant.documents.build(kind: "estimate", client: clients(:one),
      issue_date: Date.new(2026, 11, 23), title: "空行のテスト")
    estimate.document_lines.build(name: "外壁塗装", quantity: 1, unit: "式", unit_price: 100_000, tax_rate: "standard", position: 1)
    estimate.document_lines.build(name: "足場組立", quantity: 1, unit: "式", unit_price: 50_000, tax_rate: "standard", position: 2)
    estimate.save!

    get print_document_path(estimate)

    assert_response :success
    assert_equal 9, response.body.scan('class="blank-row"').size
  end

  test "text-only line saves without numbers, stays out of totals, and prints as a full-width row" do
    sign_in_as(users(:one))
    tenant = tenants(:one)
    estimate = tenant.documents.build(kind: "estimate", client: clients(:one),
      issue_date: Date.new(2026, 11, 23), title: "文字行のテスト")
    estimate.document_lines.build(name: "外壁塗装", quantity: 1, unit: "式", unit_price: 100_000, tax_rate: "standard", position: 1)
    estimate.document_lines.build(name: "【下地処理について】", text_only: true, position: 2)
    estimate.save!
    estimate.recalculate_totals!

    text_line = estimate.document_lines.detect(&:text_only?)
    assert_equal 0, text_line.amount
    assert_equal 100_000, estimate.reload.subtotal

    get print_document_path(estimate)
    assert_response :success
    assert_match 'colspan="6"', response.body
    assert_match "【下地処理について】", response.body
  end

  test "print shows three confirmation stamp boxes at the bottom" do
    sign_in_as(users(:one))

    get print_document_path(documents(:invoice_one))

    assert_response :success
    assert_match "stamp-boxes", response.body
    assert_match "承認", response.body
    assert_match "確認", response.body
    assert_match "担当", response.body
  end

  test "print reflects the tenant design settings (custom color, stripes, pattern)" do
    sign_in_as(users(:one))
    tenants(:one).update!(document_color: "#ff0000", document_striped: true, document_pattern: "dots")

    get print_document_path(documents(:invoice_one))

    assert_response :success
    assert_match "#ffd1d1", response.body, "帯はカスタム色の淡色になる"
    assert_match "nth-child(even)", response.body, "シマシマのCSSが入る"
    assert_match "radial-gradient", response.body, "背景の柄（ドット）が入る"
  end

  test "converts a document via POST" do
    sign_in_as(users(:one))

    assert_difference("Document.count", 1) do
      post convert_document_path(documents(:invoice_one), target_kind: "receipt")
    end

    converted = Document.order(:id).last
    assert_redirected_to document_path(converted)
    assert_equal "receipt", converted.kind
    assert_equal documents(:invoice_one), converted.converted_from
    assert_equal 48100, converted.total
  end

  test "rejects an invalid conversion via POST" do
    sign_in_as(users(:one))

    assert_no_difference("Document.count") do
      post convert_document_path(documents(:invoice_one), target_kind: "estimate")
    end

    assert_redirected_to document_path(documents(:invoice_one))
  end

  test "print and show label the tax as exclusive or inclusive per the tenant setting" do
    sign_in_as(users(:one))

    get print_document_path(documents(:estimate_one))
    assert_response :success
    assert_match "消費税（外税）", response.body

    get document_path(documents(:estimate_one))
    assert_match "消費税（外税）", response.body

    tenants(:one).update!(tax_display: "inclusive")

    get print_document_path(documents(:estimate_one))
    assert_match "消費税（内税）", response.body
  end

  test "print renders a qualified invoice with issuer registration number" do
    sign_in_as(users(:one))

    get print_document_path(documents(:invoice_one))

    assert_response :success
    assert_match "請求書", response.body
    assert_match tenants(:one).invoice_registration_number, response.body
    assert_match ERB::Util.html_escape(clients(:document_client).name), response.body
    assert_match "48,100円", response.body
    assert_match "10%", response.body
    assert_match "8%", response.body
  end

  private

  # 明細1行つきの帳票をモデル経由で作る（番号はテスト専用のものを使う）
  def build_document(status:)
    document = tenants(:one).documents.build(
      kind: "invoice", client: clients(:one), number: "202611-T#{SecureRandom.hex(3)}",
      issue_date: "2026-11-06", title: "テスト請求書", status: status
    )
    document.document_lines.build(name: "作業費", quantity: 1, unit_price: 1000, tax_rate: "standard")
    document.save!
    document.recalculate_totals!
    document
  end
end

class ConstructionPrintTest < ActionDispatch::IntegrationTest
  test "construction print shows cover, summary by category, and per-category details" do
    sign_in_as(users(:one))
    tenant = tenants(:one)
    category = tenant.item_categories.create!(name: "内装工事")
    item = tenant.items.create!(name: "壁クロス貼り", item_category: category)
    estimate = tenant.documents.build(kind: "estimate", client: clients(:one),
      issue_date: Date.new(2026, 11, 23), due_date: Date.new(2026, 12, 23), title: "店舗改装工事")
    estimate.document_lines.build(item: item, name: "壁クロス貼り", quantity: 10, unit: "m2", unit_price: 1500, tax_rate: "standard", position: 1)
    estimate.document_lines.build(name: "諸経費", quantity: 1, unit_price: 5000, tax_rate: "standard", position: 2)
    estimate.save!
    estimate.recalculate_totals!

    get construction_print_document_path(estimate)

    assert_response :success
    assert_match "御見積金額", response.body
    assert_match "内訳書", response.body
    assert_match "stamp-boxes", response.body, "建築様式の内訳書にも確認印の枠が出る"
    # 表紙＋内訳書＋業種別詳細2ページ（内装工事・その他）= 4か所に確認印の枠が出る
    assert_equal 4, response.body.scan('class="stamp-boxes"').size, "表紙・内訳書・各詳細ページの先頭に確認印の枠が出る"
    assert_match "内装工事", response.body
    assert_match "その他", response.body
    assert_match "A4 landscape", response.body
  end

  test "construction print orders categories by position, not by code" do
    sign_in_as(users(:one))
    tenant = tenants(:one)
    # コード順では先になる分類を、並び順（position）では後にする
    first_by_code = tenant.item_categories.create!(name: "仮設工事", position: 5)
    second_by_code = tenant.item_categories.create!(name: "解体工事", position: 1)
    item_a = tenant.items.create!(name: "足場", item_category: first_by_code)
    item_b = tenant.items.create!(name: "解体", item_category: second_by_code)
    estimate = tenant.documents.build(kind: "estimate", client: clients(:one),
      issue_date: Date.new(2026, 11, 23), title: "並び順のテスト")
    estimate.document_lines.build(item: item_a, name: "足場", quantity: 1, unit_price: 1000, tax_rate: "standard", position: 1)
    estimate.document_lines.build(item: item_b, name: "解体", quantity: 1, unit_price: 2000, tax_rate: "standard", position: 2)
    estimate.save!

    get construction_print_document_path(estimate)

    assert_response :success
    assert response.body.index("解体工事") < response.body.index("仮設工事"),
      "内訳書は並び順（position）の昇順で出る"
  end

  test "estimate page offers the construction print for construction tenants" do
    sign_in_as(users(:one))
    tenants(:one).update!(edition: "construction")

    get document_path(documents(:estimate_one))

    assert_response :success
    assert_match "建築様式", response.body
  end

  test "pdf downloads the document as a PDF" do
    sign_in_as(users(:one))

    get pdf_document_path(documents(:estimate_one))

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_match(/\A%PDF-/, response.body)
    assert_match(/attachment; filename=".*\.pdf"/, response.headers["Content-Disposition"])
  end

  test "pdf works for a draft too" do
    sign_in_as(users(:one))
    draft = tenants(:one).documents.build(kind: "estimate", client: clients(:one),
                                         title: "下書きテスト", status: "draft", issue_date: Date.current)
    draft.document_lines.build(name: "作業費", quantity: 1, unit_price: 10000, tax_rate: "standard")
    draft.save!
    draft.recalculate_totals!

    get pdf_document_path(draft)

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_match(/\A%PDF-/, response.body)
  end
end
