# 月別レポートのPDF出力。レポート画面（ReportsController#show）と同じ
# 集計・一覧を Prawn で描く。帳票PDF（DocumentPdf）とは別物で、
# 1ページ目を下端まで埋める処理やページ毎の小計は入れない。
#
# 日本語フォントは IPAexGothic を app/assets/fonts/ に同梱して使うので、
# サーバー側のシステムフォントに依存しない（DocumentPdf と同じ方式）。
require "prawn"
require "prawn/table"

class MonthlyReportPdf
  include ActiveSupport::NumberHelper

  FONT_PATH = Rails.root.join("app/assets/fonts/IPAexGothic.ttf")
  FONT_NAME = "IPAexGothic"

  # ページ番号（2ページ目以降、ページ下部中央に "<page>/<total>"）
  # DocumentPdf と同じ方式。
  PAGE_NUMBER_SIZE = 9
  PAGE_NUMBER_TOP = 22
  PAGE_NUMBER_HEIGHT = 12

  # 月の請求書一覧の列幅（合計は A4 の本文幅 511pt）
  INVOICE_COLUMN_WIDTHS = { 0 => 48, 1 => 78, 2 => 66, 3 => 95, 4 => 58, 5 => 58, 6 => 58, 7 => 50 }.freeze
  # 12ヶ月表の列幅
  MONTHLY_COLUMN_WIDTHS = { 0 => 141, 1 => 185, 2 => 185 }.freeze

  def initialize(month:, invoices:, rows:, tenant_name:, month_billed:, month_received:,
                 month_unpaid:, month_cost:, month_gross_profit:, unpaid_balance:, overdue_count:,
                 include_cost: true)
    @month = month
    @invoices = invoices
    @rows = rows
    @tenant_name = tenant_name
    @month_billed = month_billed
    @month_received = month_received
    @month_unpaid = month_unpaid
    @month_cost = month_cost
    @month_gross_profit = month_gross_profit
    @unpaid_balance = unpaid_balance
    @overdue_count = overdue_count
    @include_cost = include_cost
  end

  def render
    doc = Prawn::Document.new(page_size: "A4", margin: [ 34, 42, 34, 42 ]) do |pdf|
      @pdf = pdf
      setup_font
      draw_header
      draw_summary
      draw_invoice_list
      draw_twelve_months
    end
    stamp_page_numbers(doc)
    doc.render
  end

  private

  def setup_font
    @pdf.font_families.update(FONT_NAME => { normal: FONT_PATH.to_s, bold: FONT_PATH.to_s })
    @pdf.font FONT_NAME
    @pdf.font_size 11
  end

  # ページ番号は本文の描画が終わってから打つ（Prawn の number_pages は
  # 呼び出し時点のページ数で回るため）。1ページ目には付けない。
  # 注意: <page> は「番号を打ったページ」の通し番号になるため、1ページ目を
  # 除外すると2ページ目が「1/2」になってしまう。物理ページ番号を表示する
  # ために start_count_at: 2 で数え始める（DocumentPdf と同じ）。
  def stamp_page_numbers(doc)
    doc.number_pages("<page>/<total>",
                     at: [ doc.bounds.absolute_left, PAGE_NUMBER_TOP ],
                     width: doc.bounds.width, height: PAGE_NUMBER_HEIGHT,
                     align: :center, size: PAGE_NUMBER_SIZE,
                     start_count_at: 2,
                     page_filter: ->(page) { page > 1 })
  end

  def yen(amount)
    "#{number_to_delimited(amount.to_i)}円"
  end

  def draw_header
    @pdf.text "月別レポート", size: 18, style: :bold
    @pdf.move_down 4
    @pdf.text @month.strftime("%Y年%-m月"), size: 14, style: :bold
    @pdf.move_down 4
    @pdf.text @tenant_name.to_s, size: 11
    @pdf.text "作成日：#{Date.current.strftime('%Y年%-m月%-d日')}", size: 10, color: "555555"
    @pdf.move_down 4
    @pdf.text "現在の未入金残高 #{yen(@unpaid_balance)}　／　期限超過の請求書 #{@overdue_count}件",
              size: 10, color: "555555"
    @pdf.move_down 12
  end

  def draw_summary
    @pdf.text "当月の集計", size: 13, style: :bold
    @pdf.move_down 4
    rows = [
      [ "請求額合計", yen(@month_billed) ],
      [ "入金済み合計", yen(@month_received) ],
      [ "未入金残高", yen(@month_unpaid) ],
    ]
    # 原価計算は出すか出さないか選べる（include_cost: false なら原価合計・粗利を出さない）
    if @include_cost
      rows += [
        [ "原価合計", yen(@month_cost) ],
        [ "粗利", yen(@month_gross_profit) ],
      ]
    end
    @pdf.table(rows, column_widths: { 0 => 120, 1 => 150 }, cell_style: { size: 11, padding: [ 4, 6, 4, 0 ], borders: [ :bottom ], border_color: "DDDDDD" }) do
      column(1).align = :right
      row(rows.size - 1).font_style = :bold if @include_cost
    end
    @pdf.move_down 14
  end

  def status_label(document)
    label = document.payment_status_label.to_s
    # 期限超過は別行にして、括弧の途中で折り返さないようにする
    label += "\n（期限超過）" if document.overdue? && !document.payment_paid?
    label
  end

  # 明細行の文字サイズ・色（請求書行より一段小さく・薄くして従属させる）
  LINE_SIZE = 8.5
  LINE_COLOR = "555555"

  def format_quantity(quantity)
    quantity.frac.zero? ? quantity.to_i.to_s : quantity.to_s("F")
  end

  # 明細行のセル（請求書行の書式を上書きするため make_cell で作る）
  def line_cell(content, align: nil)
    options = { content: content, size: LINE_SIZE, text_color: LINE_COLOR,
                padding: [ 3, 4, 3, 4 ] }
    options[:align] = align if align
    @pdf.make_cell(options)
  end

  # 請求書1件の明細行。品名は番号〜件名の3列をまたいで表示し、
  # 数量・単位・単価・金額は請求額〜状態の列に寄せる。
  # 文字だけの行は品名のみ（数量・単価・金額は出さない）。
  def line_rows(document)
    document.document_lines.map do |line|
      name_cell = @pdf.make_cell(content: "　└ #{line.name}", colspan: 3,
                                 size: LINE_SIZE, text_color: LINE_COLOR,
                                 padding: [ 3, 4, 3, 4 ])
      if line.text_only?
        [ line_cell(""), name_cell, line_cell(""), line_cell(""), line_cell(""), line_cell("") ]
      else
        [ line_cell(""), name_cell,
          line_cell(format_quantity(line.quantity)),
          line_cell(line.unit.to_s),
          line_cell(yen(line.unit_price)),
          line_cell(yen(line.amount), align: :right) ]
      end
    end
  end

  def draw_invoice_list
    @pdf.text "月別の請求書一覧（#{@month.strftime('%Y年%-m月')}）", size: 13, style: :bold
    @pdf.move_down 4
    if @invoices.empty?
      @pdf.text "この月に発行した請求書はありません。", size: 10, color: "555555"
      @pdf.move_down 14
      return
    end

    header = %w[発行日 番号 取引先 件名 請求額 入金額 残額 状態]
    body = @invoices.flat_map do |document|
      [
        [
          document.issue_date.strftime("%-m/%-d"),
          document.number.to_s,
          document.client&.name.to_s,
          document.title.to_s,
          yen(document.total),
          yen(document.received_amount),
          yen([ document.balance, 0 ].max),
          status_label(document),
        ],
        *line_rows(document),
      ]
    end
    @pdf.table([ header ] + body, header: true, column_widths: INVOICE_COLUMN_WIDTHS,
               cell_style: { size: 9.5, padding: [ 4, 4, 4, 4 ], borders: [ :bottom ], border_color: "DDDDDD" }) do
      row(0).font_style = :bold
      row(0).background_color = "F5F5F5"
      column(4..6).align = :right
    end
    @pdf.move_down 14
  end

  def draw_twelve_months
    @pdf.text "月別の請求額・入金額（直近12ヶ月）", size: 13, style: :bold
    @pdf.move_down 4
    header = %w[月 請求額 入金額]
    body = @rows.map do |row|
      [ row[:month].strftime("%Y年%-m月"), yen(row[:billed]), yen(row[:received]) ]
    end
    @pdf.table([ header ] + body, header: true, column_widths: MONTHLY_COLUMN_WIDTHS,
               cell_style: { size: 10, padding: [ 4, 4, 4, 4 ], borders: [ :bottom ], border_color: "DDDDDD" }) do
      row(0).font_style = :bold
      row(0).background_color = "F5F5F5"
      column(1..2).align = :right
    end
    @pdf.move_down 6
    @pdf.text "請求額は発行済み請求書の発行月、入金額は入金日（入金月）で集計しています。",
              size: 9, color: "555555"
  end
end
