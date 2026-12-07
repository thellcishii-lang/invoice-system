require "test_helper"

class DocumentPdfTest < ActiveSupport::TestCase
  test "renders a PDF for every document kind" do
    tenant = tenants(:one)
    client = clients(:one)

    Document::KINDS.each do |kind|
      document = tenant.documents.build(kind: kind, client: client, title: "テスト工事",
                                        status: "issued", issue_date: Date.current)
      document.document_lines.build(name: "作業費", quantity: 2, unit_price: 5000, tax_rate: "standard")
      document.document_lines.build(name: "材料費", quantity: 1, unit_price: 3000, tax_rate: "reduced")
      document.document_lines.build(name: "※備考行", text_only: true)
      document.save!
      document.recalculate_totals!

      pdf = DocumentPdf.new(document).render
      assert_match(/\A%PDF-/, pdf, "#{kind} did not render a PDF")
      assert pdf.bytesize > 2000, "#{kind} PDF is suspiciously small (#{pdf.bytesize} bytes)"
    end
  end

  test "renders a received order with the client as issuer" do
    tenant = tenants(:one)
    document = tenant.documents.build(kind: "order", order_type: "received", client: clients(:one),
                                      title: "受注テスト", status: "issued", issue_date: Date.current)
    document.document_lines.build(name: "作業費", quantity: 1, unit_price: 10000, tax_rate: "standard")
    document.save!
    document.recalculate_totals!

    pdf = DocumentPdf.new(document).render
    assert_match(/\A%PDF-/, pdf)
  end
end
