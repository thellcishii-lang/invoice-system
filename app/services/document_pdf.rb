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

  def initialize(document)
    @document = document
    @tenant = document.tenant
  end

  def render
    Prawn::Document.new(page_size: "A4", margin: [ 34, 42, 34, 42 ]) do |pdf|
      @pdf = pdf
      @pdf.font_families.update(FONT_NAME => { normal: FONT_PATH.to_s, bold: FONT_PATH.to_s })
      @pdf.font FONT_NAME
      @pdf.font_size 11
      draw_logo(:top) if logo_at?(:top)
      draw_title_band
      draw_meta
      draw_parties
      draw_summary
      draw_bank_details if bank_details?
      draw_items
      draw_totals
      draw_tax_breakdown if tax_breakdown?
      draw_remarks
      draw_logo(:bottom) if logo_at?(:bottom)
      draw_stamp_boxes
    end.render
  end

  private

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
      party_address_lines(@document.client)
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
      @pdf.text "件名：#{@document.title}", size: 11
      @pdf.move_down 4
    end
    @pdf.text closing, size: 11
  end

  def draw_party_right
    if @document.received_order?
      record = @document.client
      @pdf.font_size(11) { @pdf.text record.name, style: :bold }
      @pdf.text "〒#{record.postal_code}" if record.postal_code.present?
      @pdf.text record.address if record.address.present?
      @pdf.text "TEL: #{record.phone}" if record.phone.present?
      @pdf.text "登録番号：#{record.registration_number}" if record.registration_number.present?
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

  def draw_items
    header = [ "品名", "数量", "単位", "単価（#{@tenant.inclusive? ? '税込' : '税抜'}）", "税率", "金額" ]
    rows = @document.document_lines.map do |line|
      if line.text_only?
        [ { content: line.name, colspan: 6 } ]
      else
        [ line.name, format_quantity(line.quantity), line.unit.to_s,
          "#{yen(line.unit_price)}円", tax_rate_label(line.tax_rate).to_s,
          "#{yen(line.amount)}円" ]
      end
    end
    [ ITEM_ROWS - rows.size, 0 ].max.times { rows << [ "", "", "", "", "", "" ] }
    line_count = @document.document_lines.size
    striped = @tenant.document_striped?
    @pdf.table([ header ] + rows, header: true,
               column_widths: { 0 => 208, 1 => 52, 2 => 38, 3 => 84, 4 => 38, 5 => 90 },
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
    body = @document.notes.to_s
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
