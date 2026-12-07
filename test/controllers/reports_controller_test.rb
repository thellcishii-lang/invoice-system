require "test_helper"

class ReportsControllerTest < ActionDispatch::IntegrationTest
  # フィクスチャの帳票は2026年11月基準なので、月が変わっても壊れないよう時間を固定する
  setup do
    travel_to Date.new(2026, 11, 20)
    sign_in_as(users(:one))
  end
  teardown { travel_back }

  # 税抜単価から合計 11,000 円（単価 10,000 円）などの請求書を作る
  # number を渡すと採番せずその番号を使う（フィクスチャと同月の番号衝突回避）
  def create_invoice(issue_date:, unit_price:, due_date: nil, number: nil)
    tenants(:one).documents.build(kind: "invoice", client: clients(:one), issue_date: issue_date,
                                  title: "テスト請求書", status: "issued", due_date: due_date, number: number).tap do |document|
      document.document_lines.build(name: "作業費", quantity: 1, unit_price: unit_price, tax_rate: "standard")
      document.save!
      document.recalculate_totals!
    end
  end

  # レスポンスの PDF 本文を pdftotext でテキスト化する。なければスキップ。
  def pdf_text(pdf_bytes)
    skip "pdftotext not available" unless system("which pdftotext", out: File::NULL, err: File::NULL)
    Tempfile.create([ "report_pdf", ".pdf" ]) do |file|
      file.binmode
      file.write(pdf_bytes)
      file.flush
      `pdftotext -layout #{Shellwords.escape(file.path)} - 2>/dev/null`
        .force_encoding("UTF-8").scrub
    end
  end

  test "shows twelve monthly rows" do
    get report_path

    assert_response :success
    assert_select "tbody tr", 12
  end

  test "monthly invoice list shows paid and unpaid invoices for the chosen month" do
    create_invoice(issue_date: Date.current, unit_price: 10000, number: "TEST-LIST-001")
    paid = create_invoice(issue_date: Date.current, unit_price: 20000, number: "TEST-LIST-002")
    paid.payments.create!(tenant: tenants(:one), amount: paid.total, paid_on: Date.current, method: "bank_transfer")

    get report_path(month: Date.current.strftime("%Y-%m"))

    assert_response :success
    assert_match "TEST-LIST-001", response.body
    assert_match "TEST-LIST-002", response.body
    assert_match "未入金", response.body
    assert_match "入金済み", response.body
  end

  test "aggregates billed by issue month and received by payment month" do
    this_month_invoice = create_invoice(issue_date: Date.current, unit_price: 10000) # 合計 11,000 円
    create_invoice(issue_date: Date.current << 1, unit_price: 20000, number: "TEST-202610-101") # 先月分、合計 22,000 円
    this_month_invoice.payments.create!(tenant: tenants(:one), amount: 5000, paid_on: Date.current, method: "bank_transfer")

    get report_path

    assert_response :success
    # 今月の請求額 11,000 円（フィクスチャの請求書は先月発行）
    assert_match "11,000円", response.body
    # 先月の請求額 = フィクスチャ 48,100 + 22,000 = 70,100 円
    assert_match "70,100円", response.body
    # 今月の入金額 = フィクスチャ 20,000 + 5,000 = 25,000 円
    assert_match "25,000円", response.body
  end

  test "shows current unpaid balance and overdue count summary" do
    overdue = create_invoice(issue_date: Date.current, unit_price: 10000, due_date: Date.current - 1)
    overdue.payments.create!(tenant: tenants(:one), amount: 5000, paid_on: Date.current, method: "cash")

    get report_path

    assert_response :success
    # 未入金残高 = フィクスチャ 28,100 + (11,000 - 5,000) = 34,100 円
    assert_match "34,100円", response.body
    assert_match "1件", response.body
  end

  test "redirects to login when unauthenticated" do
    sign_out

    get report_path

    assert_redirected_to new_session_path
  end

  test "PDF monthly report downloads for the selected month" do
    create_invoice(issue_date: Date.current, unit_price: 10000, number: "TEST-PDF-001")

    get report_path(month: Date.current.strftime("%Y-%m"), format: :pdf)

    assert_response :success
    assert_equal "application/pdf", response.media_type
    # Content-Disposition の日本語は RFC 5987 で % エンコードされるのでデコードして比べる
    assert_match "月別レポート_2026-11.pdf", CGI.unescape(response.headers["Content-Disposition"])
    assert response.body.start_with?("%PDF")
  end

  test "PDF filename follows the month param" do
    get report_path(month: "2026-10", format: :pdf)

    assert_response :success
    assert_match "月別レポート_2026-10.pdf", CGI.unescape(response.headers["Content-Disposition"])
  end

  test "report page has cost toggle next to PDF button" do
    get report_path(month: Date.current.strftime("%Y-%m"))

    assert_response :success
    assert_select 'form[action$=".pdf"] input[type="checkbox"][name="include_cost"]'
    assert_select 'form[action$=".pdf"] input[type="submit"][value="PDFで出す"]'
    assert_match "原価計算を含める", response.body
  end

  test "PDF omits cost rows when include_cost is 0, includes them by default" do
    create_invoice(issue_date: Date.current, unit_price: 10000, number: "TEST-PDF-C1")

    get report_path(month: Date.current.strftime("%Y-%m"), format: :pdf, include_cost: "0")

    assert_response :success
    assert_equal "application/pdf", response.media_type
    without_cost = pdf_text(response.body)
    assert_no_match "原価合計", without_cost
    assert_no_match "粗利", without_cost
    assert_match "請求額合計", without_cost

    get report_path(month: Date.current.strftime("%Y-%m"), format: :pdf)

    assert_response :success
    with_cost = pdf_text(response.body)
    assert_match "原価合計", with_cost
    assert_match "粗利", with_cost
  end

  test "annual PDF downloads for the selected period" do
    create_invoice(issue_date: Date.new(2026, 4, 10), unit_price: 10000, number: "TEST-ANN-REQ-001")

    get annual_report_path(period: 2026, format: :pdf)

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_match "年間レポート_2026年度.pdf", CGI.unescape(response.headers["Content-Disposition"])
    assert response.body.start_with?("%PDF")
  end

  test "annual PDF filename follows the period param" do
    get annual_report_path(period: 2025, format: :pdf)

    assert_response :success
    assert_match "年間レポート_2025年度.pdf", CGI.unescape(response.headers["Content-Disposition"])
  end

  test "annual PDF respects fiscal year boundaries" do
    # 決算月3月（既定）：2026年度 = 2026-04〜2027-03。2026年3月は前期。
    create_invoice(issue_date: Date.new(2026, 3, 10), unit_price: 10000, number: "TEST-ANN-B1")
    create_invoice(issue_date: Date.new(2026, 4, 10), unit_price: 10000, number: "TEST-ANN-B2")
    create_invoice(issue_date: Date.new(2027, 3, 15), unit_price: 10000, number: "TEST-ANN-B3")

    get annual_report_path(period: 2026, format: :pdf)

    assert_response :success
    text = pdf_text(response.body)
    assert_match "2026年度（2026年4月〜2027年3月）", text
    assert_no_match "TEST-ANN-B1", text
    assert_match "TEST-ANN-B2", text
    assert_match "TEST-ANN-B3", text
  end

  test "annual PDF follows the tenant's closing month" do
    tenants(:one).update!(fiscal_year_end_month: 12)
    create_invoice(issue_date: Date.new(2026, 12, 10), unit_price: 10000, number: "TEST-ANN-C1")
    create_invoice(issue_date: Date.new(2027, 1, 10), unit_price: 10000, number: "TEST-ANN-C2")

    get annual_report_path(period: 2026, format: :pdf)

    assert_response :success
    text = pdf_text(response.body)
    assert_match "2026年度（2026年1月〜2026年12月）", text
    assert_match "TEST-ANN-C1", text
    assert_no_match "TEST-ANN-C2", text
  end

  test "annual PDF omits cost when include_cost is 0, includes it by default" do
    create_invoice(issue_date: Date.new(2026, 4, 10), unit_price: 10000, number: "TEST-ANN-NC1")

    get annual_report_path(period: 2026, format: :pdf, include_cost: "0")

    assert_response :success
    without_cost = pdf_text(response.body)
    assert_no_match "原価合計", without_cost
    assert_no_match "粗利", without_cost
    assert_match "請求額合計", without_cost

    get annual_report_path(period: 2026, format: :pdf)

    assert_response :success
    with_cost = pdf_text(response.body)
    assert_match "原価合計", with_cost
    assert_match "粗利", with_cost
  end

  test "report page has annual section with period select and cost toggle" do
    get report_path

    assert_response :success
    assert_match "年間レポート", response.body
    assert_select 'form[action$="annual.pdf"] select[name="period"]'
    assert_select 'form[action$="annual.pdf"] input[type="checkbox"][name="include_cost"]'
    assert_select 'form[action$="annual.pdf"] input[type="submit"][value="年間PDFで出す"]'
    assert_match "2026年度（2026年4月〜2027年3月）", response.body
  end

  test "annual HTML redirects to the report page" do
    get annual_report_path(period: 2026)

    assert_redirected_to report_path
  end
end
