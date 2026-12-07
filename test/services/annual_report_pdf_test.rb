require "test_helper"

class AnnualReportPdfTest < ActiveSupport::TestCase
  def pdf_page_count(pdf_bytes)
    pdf_bytes.scan(%r{/Type\s*/Page(?!s)}).size
  end

  def pdftotext_available?
    system("which pdftotext", out: File::NULL, err: File::NULL)
  end

  # poppler の pdftotext で指定ページのテキストを抜く。なければスキップ。
  def pdf_page_text(pdf_bytes, page)
    skip "pdftotext not available" unless pdftotext_available?
    Tempfile.create([ "annual_report_pdf", ".pdf" ]) do |file|
      file.binmode
      file.write(pdf_bytes)
      file.flush
      `pdftotext -f #{page} -l #{page} #{Shellwords.escape(file.path)} - 2>/dev/null`
        .force_encoding("UTF-8").scrub
    end
  end

  def pdf_text(pdf_bytes)
    skip "pdftotext not available" unless pdftotext_available?
    Tempfile.create([ "annual_report_pdf", ".pdf" ]) do |file|
      file.binmode
      file.write(pdf_bytes)
      file.flush
      `pdftotext -layout #{Shellwords.escape(file.path)} - 2>/dev/null`
        .force_encoding("UTF-8").scrub
    end
  end

  def create_invoice(issue_date:, number:, lines:)
    tenants(:one).documents.build(kind: "invoice", client: clients(:one), issue_date: issue_date,
                                  title: "テスト請求書", status: "issued", number: number).tap do |document|
      lines.each do |attrs|
        document.document_lines.build(attrs)
      end
      document.save!
      document.recalculate_totals!
    end
  end

  def build_months(period:, invoices:, tenant: tenants(:one))
    range = tenant.fiscal_year_range(period)
    (0..11).map do |i|
      month = range.begin >> i
      month_invoices = invoices.select { |document| document.issue_date.beginning_of_month == month }
      {
        month: month, invoices: month_invoices,
        billed: month_invoices.sum(&:total),
        received: month_invoices.sum(&:received_amount),
        unpaid: month_invoices.sum { |document| [ document.balance, 0 ].max },
        cost: month_invoices.sum(&:cost_total),
        gross_profit: month_invoices.sum(&:gross_profit),
      }
    end
  end

  def build_pdf(period:, invoices:, include_cost: true, tenant: tenants(:one))
    months = build_months(period: period, invoices: invoices, tenant: tenant)
    AnnualReportPdf.new(
      period: period, period_label: tenant.fiscal_year_label(period),
      months: months, tenant_name: tenant.name,
      year_billed: months.sum { |m| m[:billed] },
      year_received: months.sum { |m| m[:received] },
      year_unpaid: months.sum { |m| m[:unpaid] },
      year_cost: months.sum { |m| m[:cost] },
      year_gross_profit: months.sum { |m| m[:gross_profit] },
      unpaid_balance: 123_456, overdue_count: 2,
      include_cost: include_cost
    ).render
  end

  test "renders year totals, month sections in fiscal order, invoice rows and line items" do
    first = create_invoice(
      issue_date: Date.new(2026, 4, 10), number: "TEST-ANN-001",
      lines: [
        { name: "定期保守作業", quantity: 1, unit: "式", unit_price: 10000, cost_unit_price: 4000, tax_rate: "standard" },
      ]
    )
    second = create_invoice(
      issue_date: Date.new(2027, 3, 15), number: "TEST-ANN-002",
      lines: [
        { name: "部品交換", quantity: 2, unit: "個", unit_price: 20000, cost_unit_price: 10000, tax_rate: "standard" },
      ]
    )

    text = pdf_text(build_pdf(period: 2026, invoices: [ first, second ]))

    assert_match "年間レポート", text
    assert_match "2026年度（2026年4月〜2027年3月）", text
    assert_match "Everyone's合同会社", text
    # 年間合計：請求額 55,000円／入金済み 0円／未入金残高 55,000円／原価合計 24,000円／粗利 26,000円
    assert_match "55,000円", text
    assert_match "24,000円", text
    assert_match "26,000円", text
    # 月は期首月（4月）から順に並ぶ
    assert_operator text.index("2026年4月"), :<, text.index("2027年3月")
    # 請求書と明細が自分の月の節に出る
    assert_match "TEST-ANN-001", text
    assert_match "TEST-ANN-002", text
    assert_match "定期保守作業", text
    assert_match "部品交換", text
    assert_operator text.index("TEST-ANN-001"), :>, text.index("2026年4月")
    assert_operator text.index("TEST-ANN-001"), :<, text.index("2026年5月")
    assert_operator text.index("TEST-ANN-002"), :>, text.index("2027年3月")
    # 請求書のない月は空きメッセージ
    assert_match "この月に発行した請求書はありません", text
  end

  test "omits cost and gross profit when include_cost is false" do
    invoice = create_invoice(
      issue_date: Date.new(2026, 4, 10), number: "TEST-ANN-NC1",
      lines: [
        { name: "定期保守作業", quantity: 1, unit: "式", unit_price: 10000, cost_unit_price: 4000, tax_rate: "standard" },
      ]
    )

    text = pdf_text(build_pdf(period: 2026, invoices: [ invoice ], include_cost: false))

    assert_match "年間レポート", text
    assert_match "11,000円", text
    assert_no_match "原価合計", text
    assert_no_match "粗利", text
  end

  test "includes cost and gross profit by default" do
    invoice = create_invoice(
      issue_date: Date.new(2026, 4, 10), number: "TEST-ANN-DC1",
      lines: [
        { name: "定期保守作業", quantity: 1, unit: "式", unit_price: 10000, cost_unit_price: 4000, tax_rate: "standard" },
      ]
    )

    text = pdf_text(build_pdf(period: 2026, invoices: [ invoice ]))

    assert_match "原価合計", text
    assert_match "粗利", text
    assert_match "4,000円", text
  end

  test "page numbers start on page 2" do
    invoices = (1..45).map do |i|
      create_invoice(
        issue_date: Date.new(2026, 4, 1), number: "TEST-ANN-P#{i}",
        lines: [ { name: "作業費", quantity: 1, unit_price: 10000, tax_rate: "standard" } ]
      )
    end

    pdf = build_pdf(period: 2026, invoices: invoices)
    assert_operator pdf_page_count(pdf), :>=, 2

    page1 = pdf_page_text(pdf, 1)
    assert_no_match %r{2/\d+}, page1
    page2 = pdf_page_text(pdf, 2)
    assert_match %r{2/\d+}, page2
  end
end
