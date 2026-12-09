# 帳票のPDF出力。印刷画面（app/views/documents/print.html.erb）と同じ
# レイアウトを Prawn で描く。5種の帳票すべてに対応する。
#
# 日本語フォントは IPAexGothic を app/assets/fonts/ に同梱して使うので、
# サーバー側のシステムフォントに依存しない。
require "base64"
require "prawn"
require "prawn/table"

class DocumentPdf
  include ActiveSupport::NumberHelper
  include DocumentsHelper

  FONT_PATH = Rails.root.join("app/assets/fonts/IPAexGothic.ttf")
  FONT_NAME = "IPAexGothic"

  AMOUNT_LABELS = {
    "estimate" => "お見積金額", "order" => "発注金額", "delivery" => "納品金額",
    "invoice" => "ご請求金額", "receipt" => "領収金額"
  }.freeze
  DEADLINE_LABELS = {
    "estimate" => "見積有効期限", "order" => "納期", "invoice" => "お支払期限"
  }.freeze
  # 印刷画面と同じく、明細表は11行まで空行で埋める
  ITEM_ROWS = 11
  # 空白行1行の高さ（draw_items で空白行に指定する高さ）
  BLANK_ROW_HEIGHT = 20
  # 1ページに収める際、帳票の末尾とページ下端の間に最低限あける余白
  FILL_SAFETY = 20
  # 明細表の列幅（単一表・分割表で共通）
  ITEM_COLUMN_WIDTHS = { 0 => 208, 1 => 52, 2 => 38, 3 => 84, 4 => 38, 5 => 90 }.freeze
  # ページ番号（2ページ目以降、ページ下部中央に "<page>/<total>"）
  PAGE_NUMBER_SIZE = 9
  PAGE_NUMBER_TOP = 22
  PAGE_NUMBER_HEIGHT = 12

  # mask_client_contact: AI窓口（ivk_）経由のPDFでは顧客の連絡先
  # （郵便番号・住所・電話・メール・担当者・FAX・登録番号）を伏せる。
  # 自社（テナント）の情報はそのまま。Web・メール添付の正規PDFは伏せない。
  def initialize(document, mask_client_contact: false)
    @document = document
    @tenant = document.tenant
    @mask_client_contact = mask_client_contact
  end

  def render
    probe = build_pdf(:natural)
    if probe.page_count == 1
      extra = ((probe.cursor - FILL_SAFETY) / BLANK_ROW_HEIGHT).floor
      return stamp_and_render(build_pdf(:filled, extra)) if extra.positive?

      return stamp_and_render(probe)
    end
    @trailing_height = measure_trailing_height
    stamp_and_render(build_pdf(:paginated))
  end

  private

  # ページ番号は本文の描画が終わってから打つ（Prawn の number_pages は
  # 呼び出し時点のページ数で回るため）。フッターの描画で、本文の配置や
  # ページ数には影響しない。1ページ目には付けない。
  # 注意: <page> は「番号を打ったページ」の通し番号になるため、1ページ目を
  # 除外すると2ページ目が「1/2」になってしまう。物理ページ番号を表示する
  # ために start_count_at: 2 で数え始める。
  def stamp_and_render(doc)
    doc.number_pages("<page>/<total>",
                     at: [ doc.bounds.absolute_left, PAGE_NUMBER_TOP ],
                     width: doc.bounds.width, height: PAGE_NUMBER_HEIGHT,
                     align: :center, size: PAGE_NUMBER_SIZE,
                     start_count_at: 2,
                     page_filter: ->(page) { page > 1 })
    doc.render
  end

  def build_pdf(items_mode, extra_blank_rows = 0)
    Prawn::Document.new(page_size: "A4", margin: [ 34, 42, 34, 42 ]) do |pdf|
      @pdf = pdf
      setup_font
      draw_logo(:top) if logo_at?(:top)
      draw_title_band
      draw_meta
      draw_parties
      draw_summary
      draw_bank_details if bank_details?
      case items_mode
      when :natural then draw_items(0)
      when :filled then draw_items(extra_blank_rows)
      when :paginated then draw_items_paginated
      end
      draw_totals
      draw_tax_breakdown if tax_breakdown?
      draw_remarks
      draw_logo(:bottom) if logo_at?(:bottom)
      draw_stamp_boxes
    end
  end

  def setup_font
    @pdf.font_families.update(FONT_NAME => { normal: FONT_PATH.to_s, bold: FONT_PATH.to_s })
    @pdf.font FONT_NAME
    @pdf.font_size 11
  end

  # 合計・備考・確認印ブロックの高さを、実際の描画で測る。
  # 分割表の最終ページにこの分の余白を残すために使う。
  def measure_trailing_height
    saved_pdf = @pdf
    height = nil
    Prawn::Document.new(page_size: "A4", margin: [ 34, 42, 34, 42 ]) do |pdf|
      @pdf = pdf
      setup_font
      start = @pdf.cursor
      draw_totals
      draw_tax_breakdown if tax_breakdown?
      draw_remarks
      draw_logo(:bottom) if logo_at?(:bottom)
      draw_stamp_boxes
      height = start - @pdf.cursor
    end
    @pdf = saved_pdf
    height
  end

  def logo_at?(position)
    @tenant.logo_image? && @tenant.logo_placement_value == position.to_s && !@document.received_order?
  end

  def bank_details?
    (@document.estimate? || @document.invoice?) && @tenant.bank_details_text.present?
  end

  def tax_breakdown?
    (@document.invoice? || @document.receipt?) && @document.tax_breakdown.size >= 2
  end

  def draw_logo(position)
    io = image_io(@tenant.logo_image_data)
    return unless io

    @pdf.image io, height: 37, position: @tenant.logo_alignment_value.to_sym
    @pdf.move_down 8
  rescue => e
    Rails.logger.warn("DocumentPdf: logo skipped: #{e.message}")
    nil
  end

  def draw_title_band
    band_h = 28
    top = @pdf.cursor
    @pdf.fill_color hex(band_color_for(@document))
    @pdf.fill_rectangle [ @pdf.bounds.left, top ], @pdf.bounds.width, band_h
    @pdf.fill_color hex(band_text_color_for(@document))
    @pdf.bounding_box([ @pdf.bounds.left, top ], width: @pdf.bounds.width, height: band_h) do
      @pdf.text @document.kind_label, align: :center, valign: :center,
                size: 18, style: :bold, character_spacing: 6
    end
    @pdf.fill_color "000000"
    @pdf.move_down 12
  end

  def draw_meta
    lines = [ "#{@document.received_order? ? '発注日' : '発行日'}：#{@document.issue_date.strftime('%Y年%m月%d日')}" ]
    lines << "番号：#{@document.number}"
    lines << "お支払期限：#{@document.due_date.strftime('%Y年%m月%d日')}" if @document.invoice? && @document.due_date
    lines << "納期：#{@document.due_date.strftime('%Y年%m月%d日')}" if @document.purchase_order? && @document.due_date
    @pdf.text lines.join("\n"), align: :right, size: 11, leading: 4
    @pdf.move_down 8
  end

  def draw_parties
    top = @pdf.cursor
    left_w = 290
    gap = 20
    right_w = @pdf.bounds.width - left_w - gap
    seal = @document.received_order? ? :stamp : (@tenant.seal_image? ? :seal : nil)
    seal_w = seal ? 60 : 0

    @pdf.bounding_box([ @pdf.bounds.left, top ], width: left_w) do
      draw_party_left
      @left_bottom = @pdf.y
    end
    @pdf.bounding_box([ @pdf.bounds.left + left_w + gap, top ], width: right_w - seal_w) do
      draw_party_right
      @right_bottom = @pdf.y
    end
    draw_seal_or_stamp(top, seal) if seal
    @pdf.y = [ @left_bottom, @right_bottom ].min
    @pdf.move_down 16
  end

  # 受注した発注書は宛先が自社、通常は宛先が取引先
  def draw_party_left
    if @document.received_order?
      party_name("#{@tenant.name} 御中")
      party_address_lines(@tenant)
      party_title_section("下記内容で発注します。")
    else
      party_name("#{@document.client.name} 様")
      if @mask_client_contact
        @pdf.text "（AI窓口用：顧客の連絡先は伏せています）", size: 10
        @pdf.move_down 6
      else
        party_address_lines(@document.client)
      end
      party_title_section("下記の通り#{@document.kind_label.sub(/書$/, '')}申し上げます。")
    end
  end

  def party_name(name)
    @pdf.font_size(16) { @pdf.text name }
    @pdf.stroke_horizontal_rule
    @pdf.move_down 6
  end

  def party_address_lines(record)
    lines = []
    lines << "〒#{record.postal_code}" if record.postal_code.present?
    lines << record.address if record.address.present?
    lines.each { |line| @pdf.text line, size: 11 }
    @pdf.move_down 6 if lines.any?
  end

  def party_title_section(closing)
    if @document.title.present?
      @pdf.text "件名：#{scrub(@document.title)}", size: 11
      @pdf.move_down 4
    end
    @pdf.text closing, size: 11
  end

  def draw_party_right
    if @document.received_order?
      record = @document.client
      @pdf.font_size(11) { @pdf.text record.name, style: :bold }
      if @mask_client_contact
        @pdf.text "（AI窓口用：顧客の連絡先は伏せています）", size: 10
      else
        @pdf.text "〒#{record.postal_code}" if record.postal_code.present?
        @pdf.text record.address if record.address.present?
        @pdf.text "TEL: #{record.phone}" if record.phone.present?
        @pdf.text "登録番号：#{record.registration_number}" if record.registration_number.present?
      end
    else
      @pdf.font_size(11) { @pdf.text @tenant.name, style: :bold }
      @pdf.text "〒#{@tenant.postal_code}" if @tenant.postal_code.present?
      @pdf.text @tenant.address if @tenant.address.present?
      @pdf.text "TEL: #{@tenant.phone}" if @tenant.phone.present?
      @pdf.text "登録番号：#{@tenant.invoice_registration_number}" if @tenant.invoice_registration_number.present?
    end
  end

  def draw_seal_or_stamp(top, kind)
    x = @pdf.bounds.right - 60
    if kind == :stamp
      @pdf.stroke_color "bbbbbb"
      @pdf.stroke_rectangle [ x, top ], 60, 60
      @pdf.stroke_color "000000"
      @pdf.fill_color "bbbbbb"
      @pdf.bounding_box([ x, top ], width: 60, height: 60) do
        @pdf.text "印", align: :center, valign: :center, size: 14
      end
      @pdf.fill_color "000000"
    else
      io = image_io(@tenant.seal_image_data)
      @pdf.image io, at: [ x, top ], width: 60, height: 60 if io
    end
  rescue => e
    Rails.logger.warn("DocumentPdf: seal skipped: #{e.message}")
    nil
  end

  def draw_summary
    headers = [ AMOUNT_LABELS[@document.kind_value], "消費税（#{@tenant.inclusive? ? '内税' : '外税'}）" ]
    row = [ "#{yen(@document.total)}円（税込）", "#{yen(@document.tax_amount)}円" ]
    deadline = DEADLINE_LABELS[@document.kind_value]
    if deadline && @document.due_date
      headers << deadline
      row << @document.due_date.strftime("%Y年%m月%d日")
    end
    widths = headers.size == 3 ? { 0 => 230, 1 => 140, 2 => 140 } : { 0 => 300, 1 => 210 }
    band = hex(band_color_for(@document))
    band_text = hex(band_text_color_for(@document))
    @pdf.table([ headers, row ], column_widths: widths,
               cell_style: { size: 11, padding: [ 4, 6 ], border_color: "666666" }) do
      row(0).background_color = band
      row(0).text_color = band_text
      row(1).column(0).font_style = :bold
      row(1).column(0).size = 16
    end
    @pdf.move_down 12
  end

  def draw_bank_details
    @pdf.text "お振込先", size: 11
    @pdf.move_down 2
    @pdf.table([ [ @tenant.bank_details_text ] ],
               cell_style: { size: 11, padding: [ 6, 6 ], border_color: "666666" })
    @pdf.move_down 12
  end

  def draw_items(extra_blank_rows = 0)
    header = [ "品名", "数量", "単位", "単価（#{@tenant.inclusive? ? '税込' : '税抜'}）", "税率", "金額" ]
    rows = @document.document_lines.map do |line|
      if line.text_only?
        [ { content: scrub(line.name), colspan: 6 } ]
      else
        [ scrub(line.name), format_quantity(line.quantity), line.unit.to_s,
          "#{yen(line.unit_price)}円", tax_rate_label(line.tax_rate).to_s,
          "#{yen(line.amount)}円" ]
      end
    end
    [ ITEM_ROWS - rows.size, 0 ].max.times { rows << [ "", "", "", "", "", "" ] }
    extra_blank_rows.times { rows << [ "", "", "", "", "", "" ] }
    line_count = @document.document_lines.size
    striped = @tenant.document_striped?
    @pdf.table([ header ] + rows, header: true,
               column_widths: ITEM_COLUMN_WIDTHS,
               cell_style: { size: 11, padding: [ 4, 6 ], border_color: "666666" }) do
      row(0).background_color = "f0f0f0"
      columns(1).align = :right
      columns(3).align = :right
      columns(5).align = :right
      cells.borders = [ :left, :right, :top, :bottom ]
      (line_count + 1...rows.size + 1).each { |i| row(i).height = 20 }
      if striped
        rows.each_index { |i| row(i + 1).background_color = "eef2f7" if i.odd? }
      end
    end
  end

  # 明細表が複数ページにまたがる場合、ページごとに表を分けて描き、各ページの
  # 表の末尾にそのページの行だけの「ページ小計」行を入れる。単一ページの帳票
  # では使わない（合計表がその役割を果たす）。
  def draw_items_paginated
    rows = items_table_rows
    header = items_table_header
    header_h = items_row_height(header)
    subtotal_h = items_subtotal_row_height
    first_available = @pdf.cursor
    chunks = paginate_items(rows, header_h, subtotal_h, first_available)
    global_index = 0
    chunks.each_with_index do |chunk, page_index|
      @pdf.start_new_page if page_index.positive?
      draw_items_chunk(chunk, header, global_index)
      global_index += chunk.size
    end
  end

  # 明細行＋11行までの空白行。各行の高さは Prawn の height_of で測る
  # （セル余白込み。実測で prawn-table の行高と一致することを確認済み）。
  def items_table_rows
    rows = @document.document_lines.map do |line|
      if line.text_only?
        cells = [ { content: scrub(line.name), colspan: 6 } ]
        amount = 0
      else
        cells = [ scrub(line.name), format_quantity(line.quantity), line.unit.to_s,
                  "#{yen(line.unit_price)}円", tax_rate_label(line.tax_rate).to_s,
                  "#{yen(line.amount)}円" ]
        amount = line.amount.to_i
      end
      { cells: cells, amount: amount, height: items_row_height(cells), blank: false }
    end
    [ ITEM_ROWS - rows.size, 0 ].max.times do
      rows << { cells: [ "", "", "", "", "", "" ], amount: 0, height: BLANK_ROW_HEIGHT, blank: true }
    end
    rows
  end

  def items_table_header
    [ "品名", "数量", "単位", "単価（#{@tenant.inclusive? ? '税込' : '税抜'}）", "税率", "金額" ]
  end

  def items_row_height(cells)
    if cells.size == 1 && cells[0].is_a?(Hash) && cells[0][:colspan]
      @pdf.height_of(cells[0][:content].to_s, width: ITEM_COLUMN_WIDTHS.values.sum - 12) + 8
    else
      cells.each_with_index.map do |cell, i|
        @pdf.height_of(cell.to_s, width: ITEM_COLUMN_WIDTHS[i] - 12) + 8
      end.max
    end
  end

  # ページ小計行の高さ。金額はページ小計が最大でも総小計を超えないので、
  # 総小計の金額で測った値を上限として使う（チャンクごとの合計に依存しない）。
  def items_subtotal_row_height
    label_h = @pdf.height_of("ページ小計", width: ITEM_COLUMN_WIDTHS.values_at(0, 1, 2, 3, 4).sum - 12) + 8
    amount_h = @pdf.height_of("#{yen(@document.subtotal)}円", width: ITEM_COLUMN_WIDTHS[5] - 12) + 8
    [ label_h, amount_h ].max
  end

  def subtotal_row_cells(sum)
    [ { content: "ページ小計", colspan: 5 }, "#{yen(sum)}円" ]
  end

  # 行をページ単位に分ける。各ページは見出し＋行＋ページ小計行で収まる
  # ように詰める。1行だけではページに収まらない場合はそのまま入れる。
  def paginate_items(rows, header_h, subtotal_h, first_available)
    chunks = []
    current = []
    current_h = header_h + subtotal_h
    available = first_available
    rows.each do |row|
      if !current.empty? && current_h + row[:height] > available
        chunks << current
        current = []
        current_h = header_h + subtotal_h
        available = @pdf.bounds.height
      end
      current << row
      current_h += row[:height]
    end
    chunks << current unless current.empty?
    ensure_trailing_fits(chunks, header_h, subtotal_h, first_available)
    chunks
  end

  # 最終チャンクは合計・備考・確認印と同ページに収まる必要がある。
  # 収まらなければ行を次のチャンクへ移し、新しい最終ページを作る。
  def ensure_trailing_fits(chunks, header_h, subtotal_h, first_available)
    loop do
      last = chunks.last
      last_h = header_h + subtotal_h + last.sum { |row| row[:height] }
      available = chunks.size == 1 ? first_available : @pdf.bounds.height
      break if last_h + @trailing_height <= available
      break if last.size <= 1

      chunks << [ last.pop ]
    end
  end

  def draw_items_chunk(chunk, header, global_index)
    subtotal = chunk.sum { |row| row[:amount] }
    table_rows = [ header ] + chunk.map { |row| row[:cells] } + [ subtotal_row_cells(subtotal) ]
    striped = @tenant.document_striped?
    @pdf.table(table_rows, header: true,
               column_widths: ITEM_COLUMN_WIDTHS,
               cell_style: { size: 11, padding: [ 4, 6 ], border_color: "666666" }) do
      row(0).background_color = "f0f0f0"
      columns(1).align = :right
      columns(3).align = :right
      columns(5).align = :right
      cells.borders = [ :left, :right, :top, :bottom ]
      chunk.each_with_index do |row, i|
        row(i + 1).height = BLANK_ROW_HEIGHT if row[:blank]
      end
      if striped
        chunk.each_with_index do |row, i|
          row(i + 1).background_color = "eef2f7" if (global_index + i).odd?
        end
      end
      row(table_rows.size - 1).font_style = :bold
    end
  end

  def draw_totals
    @pdf.move_down 10
    data = [
      [ "小計（税抜）", "#{yen(@document.subtotal)}円" ],
      [ "消費税（#{@tenant.inclusive? ? '内税' : '外税'}）", "#{yen(@document.tax_amount)}円" ],
      [ "合計（税込）", "#{yen(@document.total)}円" ]
    ]
    @pdf.table(data, column_widths: { 0 => 200, 1 => 120 }, position: :right,
               cell_style: { size: 11, padding: [ 2, 4 ], border_color: "666666",
                             borders: [ :left, :right, :top, :bottom ] }) do
      row(2).font_style = :bold
      row(2).size = 13
      columns(1).align = :right
    end
  end

  def draw_tax_breakdown
    @pdf.move_down 12
    header = [ "税率", "対象金額（税抜）", "消費税額" ]
    rows = DocumentTaxCalculator::RATES.each_key.filter_map do |rate|
      group = @document.tax_breakdown[rate]
      next unless group

      [ tax_rate_label(rate), "#{yen(group['subtotal'])}円", "#{yen(group['tax'])}円" ]
    end
    @pdf.table([ header ] + rows, column_widths: { 0 => 120, 1 => 100, 2 => 100 },
               cell_style: { size: 11, padding: [ 4, 6 ], border_color: "666666",
                             borders: [ :left, :right, :top, :bottom ] }) do
      row(0).font_style = :bold
      columns(1).align = :right
      columns(2).align = :right
    end
  end

  def draw_remarks
    @pdf.move_down 18
    band_h = 22
    top = @pdf.cursor
    @pdf.fill_color hex(band_color_for(@document))
    @pdf.fill_rectangle [ @pdf.bounds.left, top ], @pdf.bounds.width, band_h
    @pdf.fill_color hex(band_text_color_for(@document))
    @pdf.bounding_box([ @pdf.bounds.left, top ], width: @pdf.bounds.width, height: band_h) do
      @pdf.indent(10) { @pdf.text "備考", valign: :center, size: 11, style: :bold }
    end
    @pdf.fill_color "000000"
    body = scrub(@document.notes.to_s)
    height = [ 45, body.lines.count * 15 + 16 ].max
    @pdf.table([ [ body ] ], column_widths: { 0 => @pdf.bounds.width },
               cell_style: { size: 11, padding: [ 8, 10 ], border_color: "000000" }) do
      row(0).height = height
    end
  end

  def draw_stamp_boxes
    @pdf.move_down 20
    @pdf.table([ %w[承認 確認 担当], [ "", "", "" ] ],
               column_widths: { 0 => 62, 1 => 62, 2 => 62 }, position: :right,
               cell_style: { size: 10, align: :center, border_color: "000000", padding: [ 2, 0 ] }) do
      row(1).height = 57
    end
  end

  # AI窓口用PDFでは、件名・備考・明細名に顧客連絡先の値がそのまま
  # 書かれていても伏せる（登録値との完全一致置換）。
  def scrub(text)
    return text unless @mask_client_contact && text.present?

    client = @document.client
    values = [ client.email, client.phone, client.fax_number, client.postal_code,
               client.address, client.contact_person, client.registration_number ]
             .compact.map(&:to_s).select { |v| v.length >= 3 }.uniq
    values.reduce(text.to_s) { |t, v| t.gsub(v, "●●●") }
  end

  def yen(amount)
    number_to_delimited(amount.to_i)
  end

  # Prawn は "#" 付きの16進色を受け付けないので外す
  def hex(color)
    color.to_s.delete("#")
  end

  def image_io(base64_data)
    return nil if base64_data.blank?

    StringIO.new(Base64.decode64(base64_data))
  end
end
