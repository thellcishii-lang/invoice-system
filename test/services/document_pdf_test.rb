require "test_helper"

class DocumentPdfTest < ActiveSupport::TestCase
  THIRTY_ITEMS = [
    [ "業務用デスク", 5, "台", 48000 ], [ "オフィスチェア", 10, "脚", 18500 ],
    [ "ノートパソコン", 8, "台", 128000 ], [ "モニター 27インチ", 8, "台", 32000 ],
    [ "複合機リース料", 12, "月", 15000 ], [ "会議用テーブル", 3, "台", 65000 ],
    [ "書庫キャビネット", 6, "台", 24000 ], [ "ホワイトボード", 4, "台", 9800 ],
    [ "シュレッダー", 2, "台", 22000 ], [ "電話機", 10, "台", 6800 ],
    [ "LAN工事費", 1, "式", 85000 ], [ "電気工事費", 1, "式", 120000 ],
    [ "内装工事費", 1, "式", 450000 ], [ "カーペット張替", 120, "㎡", 3500 ],
    [ "ブラインド取付", 12, "窓", 12500 ], [ "LED照明器具", 24, "台", 9800 ],
    [ "空調クリーニング", 6, "台", 12000 ], [ "防犯カメラ", 4, "台", 45000 ],
    [ "金庫", 1, "台", 78000 ], [ "ロッカー", 8, "台", 16000 ],
    [ "パソコン設定費", 8, "台", 8500 ], [ "データ移行作業", 1, "式", 60000 ],
    [ "社員研修費", 20, "名", 15000 ], [ "名刺印刷", 20, "箱", 2500 ],
    [ "封筒印刷", 10, "箱", 3800 ], [ "パンフレット制作", 1, "式", 180000 ],
    [ "ホームページ更新費", 1, "式", 95000 ], [ "保守サポート料", 12, "月", 20000 ],
    [ "消耗品セット", 5, "式", 9800 ], [ "清掃費", 12, "回", 18000 ],
  ].freeze

  # PDF のページ数（Prawn が出す /Type /Page を数える）
  def pdf_page_count(pdf_bytes)
    pdf_bytes.scan(%r{/Type\s*/Page(?!s)}).size
  end

  def pdftotext_available?
    system("which pdftotext", out: File::NULL, err: File::NULL)
  end

  # poppler の pdftotext で指定ページのテキストを抜く。なければスキップ。
  def pdf_page_text(pdf_bytes, page)
    skip "pdftotext not available" unless pdftotext_available?
    Tempfile.create([ "document_pdf", ".pdf" ]) do |file|
      file.binmode
      file.write(pdf_bytes)
      file.flush
      `pdftotext -f #{page} -l #{page} #{Shellwords.escape(file.path)} - 2>/dev/null`
        .force_encoding("UTF-8").scrub
    end
  end

  # 確認印欄の「承認」の文字の上端（ページ上端からの pt）。帳票の末尾が
  # ページのどこまで届いているかの目安にする。
  def stamp_boxes_y_min(pdf_bytes, page)
    skip "pdftotext not available" unless pdftotext_available?
    Tempfile.create([ "document_pdf", ".pdf" ]) do |file|
      file.binmode
      file.write(pdf_bytes)
      file.flush
      out = `pdftotext -bbox -f #{page} -l #{page} #{Shellwords.escape(file.path)} - 2>/dev/null`
        .force_encoding("UTF-8").scrub
      match = out.match(/<word xMin="[\d.]+" yMin="([\d.]+)"[^>]*>承認<\/word>/)
      assert match, "stamp boxes not found on page #{page}"
      match[1].to_f
    end
  end

  def build_document(lines, kind: "estimate")
    tenant = tenants(:one)
    document = tenant.documents.build(kind: kind, client: clients(:one),
                                      title: "テスト", status: "issued", issue_date: Date.current)
    document.due_date = Date.current + 30 if kind == "invoice"
    lines.each do |name, qty, unit, price|
      document.document_lines.build(name: name, quantity: qty, unit: unit,
                                    unit_price: price, tax_rate: "standard")
    end
    document.save!
    document.recalculate_totals!
    document
  end

  def page_subtotal(page_text)
    match = page_text.match(/ページ小計\s*([\d,]+)円/)
    match && match[1].delete(",").to_i
  end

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

  test "stretches a short document to the bottom of page 1" do
    document = build_document([ [ "作業費", 2, "式", 5000 ], [ "材料費", 1, "式", 3000 ],
                                [ "出張費", 1, "式", 8000 ] ])
    pdf = DocumentPdf.new(document).render

    assert_equal 1, pdf_page_count(pdf)
    page_text = pdf_page_text(pdf, 1)
    assert_not_includes page_text, "ページ小計"
    assert_no_match(%r{\d+/\d+}, page_text)
    # 埋める前は確認印がページの65%あたりで終わる。埋めた後は下端近くまで届く。
    assert_operator stamp_boxes_y_min(pdf, 1), :>, 680
  end

  test "does not fill a multi-page document" do
    document = build_document(THIRTY_ITEMS)
    pdf = DocumentPdf.new(document).render

    assert_equal 2, pdf_page_count(pdf)
    # 2ページ目は合計・備考・確認印のあとで自然に終わる（下まで伸ばさない）
    assert_operator stamp_boxes_y_min(pdf, 2), :<, 500
  end

  test "numbers pages from page 2" do
    document = build_document(THIRTY_ITEMS)
    pdf = DocumentPdf.new(document).render

    assert_no_match(%r{\d+/\d+}, pdf_page_text(pdf, 1))
    assert_includes pdf_page_text(pdf, 2), "2/2"

    sixty_items = THIRTY_ITEMS + THIRTY_ITEMS.map { |n, q, u, p| [ "#{n}（追加）", q, u, p ] }
    long_document = build_document(sixty_items)
    long_pdf = DocumentPdf.new(long_document).render

    assert_equal 3, pdf_page_count(long_pdf)
    assert_no_match(%r{\d+/\d+}, pdf_page_text(long_pdf, 1))
    assert_includes pdf_page_text(long_pdf, 2), "2/3"
    assert_includes pdf_page_text(long_pdf, 3), "3/3"
  end

  test "shows per-page subtotals that add up to the grand subtotal" do
    document = build_document(THIRTY_ITEMS)
    pdf = DocumentPdf.new(document).render

    assert_equal 2, pdf_page_count(pdf)
    page1 = pdf_page_text(pdf, 1)
    page2 = pdf_page_text(pdf, 2)
    # 1ページ目は26行、2ページ目は残り4行（自然な区切りにページ小計行が入る分）
    assert_equal 4_989_400, page_subtotal(page1)
    assert_equal 600_000, page_subtotal(page2)
    assert_equal document.subtotal, page_subtotal(page1) + page_subtotal(page2)
    # 合計表の総小計はそのまま残る
    assert_includes page2, "5,589,400円"

    sixty_items = THIRTY_ITEMS + THIRTY_ITEMS.map { |n, q, u, p| [ "#{n}（追加）", q, u, p ] }
    long_document = build_document(sixty_items)
    long_pdf = DocumentPdf.new(long_document).render

    subtotals = (1..3).map { |page| page_subtotal(pdf_page_text(long_pdf, page)) }
    assert_equal [ 4_989_400, 5_973_400, 216_000 ], subtotals
    assert_equal long_document.subtotal, subtotals.sum
  end
  test "masked pdf hides client contact info" do
    document = build_document([ [ "作業費", 1, "式", 5000 ] ])
    client = document.client
    masked = pdf_page_text(DocumentPdf.new(document, mask_client_contact: true).render, 1)
    assert_not_includes masked, client.address
    assert_not_includes masked, client.postal_code
    assert_includes masked, "顧客の連絡先は伏せています"
    assert_includes masked, client.name

    plain = pdf_page_text(DocumentPdf.new(document).render, 1)
    assert_includes plain, client.address
  end

end
