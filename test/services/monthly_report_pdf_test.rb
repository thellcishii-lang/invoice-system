require "test_helper"

class MonthlyReportPdfTest < ActiveSupport::TestCase
  def pdf_page_count(pdf_bytes)
    pdf_bytes.scan(%r{/Type\s*/Page(?!s)}).size
  end

  def pdftotext_available?
    system("which pdftotext", out: File::NULL, err: File::NULL)
  end

  # poppler の pdftotext で指定ページのテキストを抜く。なければスキップ。
  def pdf_page_text(pdf_bytes, page)
    skip "pdftotext not available" unless pdftotext_available?
    Tempfile.create([ "monthly_report_pdf", ".pdf" ]) do |file|
      file.binmode
      file.write(pdf_bytes)
      file.flush
      `pdftotext -f #{page} -l #{page} #{Shellwords.escape(file.path)} - 2>/dev/null`
        .force_encoding("UTF-8").scrub
    end
  end

  def pdf_text(pdf_bytes)
    skip "pdftotext not available" unless pdftotext_available?
    Tempfile.create([ "monthly_report_pdf", ".pdf" ]) do |file|
      file.binmode
      file.write(pdf_bytes)
      file.flush
      `pdftotext -layout #{Shellwords.escape(file.path)} - 2>/dev/null`
        .force_encoding("UTF-8").scrub
    end
  end

  def create_invoice(issue_date:, unit_price:, due_date: nil, number: nil)
    tenants(:one).documents.build(kind: "invoice", client: clients(:one), issue_date: issue_date,
                                  title: "テスト請求書", status: "issued", due_date: due_date, number: number).tap do |document|
      document.document_lines.build(name: "作業費", quantity: 1, unit_price: unit_price, tax_rate: "standard")
      document.save!
      document.recalculate_totals!
    end
  end

  def twelve_rows
    (0..11).map do |i|
      { month: Date.new(2026, 11, 1) << i, billed: 100_000 + i * 10_000, received: 90_000 + i * 10_000 }
    end.reverse
  end

  def build_pdf(month:, invoices:, rows: twelve_rows)
    MonthlyReportPdf.new(
      month: month, invoices: invoices, rows: rows, tenant_name: tenants(:one).name,
      month_billed: invoices.sum(&:total), month_received: invoices.sum(&:received_amount),
      month_unpaid: invoices.sum { |document| [ document.balance, 0 ].max },
      month_cost: invoices.sum(&:cost_total), month_gross_profit: invoices.sum(&:gross_profit),
      unpaid_balance: 123_456, overdue_count: 2
    ).render
  end

  test "renders month totals, invoice rows and status labels" do
    unpaid = create_invoice(issue_date: Date.new(2026, 11, 10), unit_price: 10000, number: "TEST-RPT-001")
    paid = create_invoice(issue_date: Date.new(2026, 11, 15), unit_price: 20000, number: "TEST-RPT-002")
    paid.payments.create!(tenant: tenants(:one), amount: paid.total, paid_on: Date.new(2026, 11, 20), method: "bank_transfer")

    text = pdf_text(build_pdf(month: Date.new(2026, 11, 1), invoices: [ unpaid, paid ]))

    assert_match "月別レポート", text
    assert_match "2026年11月", text
    assert_match "Everyone's合同会社", text
    # 請求額合計 33,000円／入金済み合計 22,000円／未入金残高 11,000円
    assert_match "33,000円", text
    assert_match "22,000円", text
    assert_match "11,000円", text
    assert_match "TEST-RPT-001", text
    assert_match "TEST-RPT-002", text
    assert_match "未入金", text
    assert_match "入金済み", text
    # 12ヶ月表の行（2026年11月は請求額 100,000円）
    assert_match "100,000円", text
  end

  test "shows overdue mark for unpaid past-due invoices" do
    overdue = create_invoice(issue_date: Date.new(2026, 11, 5), unit_price: 10000,
                             due_date: Date.new(2026, 11, 9), number: "TEST-RPT-003")

    travel_to Date.new(2026, 11, 20) do
      text = pdf_text(build_pdf(month: Date.new(2026, 11, 1), invoices: [ overdue ]))
      assert_match "期限超過", text
    end
  end

  test "shows empty message when the month has no invoices" do
    text = pdf_text(build_pdf(month: Date.new(2026, 11, 1), invoices: []))

    assert_match "この月に発行した請求書はありません", text
    assert_match "0円", text
  end

  test "page numbers start on page 2" do
    invoices = (1..45).map do |i|
      create_invoice(issue_date: Date.new(2026, 11, 1), unit_price: 10000, number: "TEST-RPT-P#{i}")
    end

    pdf = build_pdf(month: Date.new(2026, 11, 1), invoices: invoices)
    assert_operator pdf_page_count(pdf), :>=, 2

    # このテストの請求書はすべて 11/1 発行なので、"2/N" はページ番号だけ
    page1 = pdf_page_text(pdf, 1)
    assert_no_match %r{2/\d+}, page1
    page2 = pdf_page_text(pdf, 2)
    assert_match %r{2/\d+}, page2
  end
end
