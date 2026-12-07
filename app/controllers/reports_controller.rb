class ReportsController < ApplicationController
  def show
    tenant = Current.tenant
    first_month = Date.current.beginning_of_month << 11
    last_day = Date.current.end_of_month

    billed_by_month = tenant.documents.invoice.issued
      .where(issue_date: first_month..last_day)
      .group_by { |document| document.issue_date.beginning_of_month }
      .transform_values { |documents| documents.sum(&:total) }
    received_by_month = tenant.payments
      .where(paid_on: first_month..last_day)
      .group_by { |payment| payment.paid_on.beginning_of_month }
      .transform_values { |payments| payments.sum(&:amount) }

    @rows = (0..11).map do |i|
      month = first_month >> i
      { month: month, billed: billed_by_month[month] || 0, received: received_by_month[month] || 0 }
    end.reverse

    unpaid = tenant.documents.unpaid_invoices.includes(:payments)
    @unpaid_balance = unpaid.sum(&:balance)
    @overdue_count = unpaid.count { |document| document.overdue? }

    # 月別の請求書一覧（入金済み・未入金が分かるように）
    @month = parse_month(params[:month])
    month_range = @month..@month.end_of_month
    @invoices = tenant.documents.invoice.issued
      .where(issue_date: month_range)
      .includes(:client, :payments, :document_lines)
      .order(:issue_date, :id)
    @month_billed = @invoices.sum(&:total)
    @month_received = @invoices.sum(&:received_amount)
    @month_unpaid = @invoices.sum { |document| [ document.balance, 0 ].max }
    @month_cost = @invoices.sum(&:cost_total)
    @month_gross_profit = @invoices.sum(&:gross_profit)

    # 年間レポートの期の選択肢（現在の期とその前の2期）
    @period_options = [ tenant.current_fiscal_year, tenant.current_fiscal_year - 1,
                        tenant.current_fiscal_year - 2 ].map do |year|
      [ tenant.fiscal_year_label(year), year ]
    end

    respond_to do |format|
      format.html
      format.pdf do
        send_data MonthlyReportPdf.new(
          month: @month, invoices: @invoices, rows: @rows, tenant_name: tenant.name,
          month_billed: @month_billed, month_received: @month_received,
          month_unpaid: @month_unpaid, month_cost: @month_cost,
          month_gross_profit: @month_gross_profit,
          unpaid_balance: @unpaid_balance, overdue_count: @overdue_count,
          include_cost: params[:include_cost] != "0"
        ).render,
                  filename: "月別レポート_#{@month.strftime('%Y-%m')}.pdf",
                  type: "application/pdf", disposition: "attachment"
      end
    end
  end

  # 年間レポート（期ごとのPDF）。period は期首の年（例：決算月3月なら
  # period=2026 が 2026年度 = 2026-04〜2027-03）。
  def annual
    tenant = Current.tenant
    period = parse_period(params[:period])
    range = tenant.fiscal_year_range(period)
    invoices = tenant.documents.invoice.issued
      .where(issue_date: range)
      .includes(:client, :payments, :document_lines)
      .order(:issue_date, :id)

    months = (0..11).map do |i|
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

    unpaid = tenant.documents.unpaid_invoices.includes(:payments)
    # 原価計算は出すか出さないか選べる（include_cost=0 なら原価合計・粗利を出さない）。
    # チェックボックスが外れると hidden の "0" だけが送られる。未指定は出す。
    include_cost = params[:include_cost] != "0"

    respond_to do |format|
      format.html { redirect_to report_path }
      format.pdf do
        send_data AnnualReportPdf.new(
          period: period, period_label: tenant.fiscal_year_label(period),
          months: months, tenant_name: tenant.name,
          year_billed: months.sum { |m| m[:billed] },
          year_received: months.sum { |m| m[:received] },
          year_unpaid: months.sum { |m| m[:unpaid] },
          year_cost: months.sum { |m| m[:cost] },
          year_gross_profit: months.sum { |m| m[:gross_profit] },
          unpaid_balance: unpaid.sum(&:balance),
          overdue_count: unpaid.count { |document| document.overdue? },
          include_cost: include_cost
        ).render,
                  filename: "年間レポート_#{period}年度.pdf",
                  type: "application/pdf", disposition: "attachment"
      end
    end
  end

  private
    def parse_period(value)
      return Current.tenant.current_fiscal_year if value.blank?

      Integer(value)
    rescue ArgumentError, TypeError
      Current.tenant.current_fiscal_year
    end

    def parse_month(value)
      return Date.current.beginning_of_month if value.blank?

      Date.strptime(value, "%Y-%m").beginning_of_month
    rescue ArgumentError
      Date.current.beginning_of_month
    end
end
