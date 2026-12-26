module Operator
  class DashboardsController < BaseController
    MONTHLY_PRICE = 2_500
    YEARLY_PRICE = 25_000

    def show
      @tenants = Tenant.includes(:users).order(created_at: :desc)
      @construction_tenants = @tenants.select(&:construction?)
      @general_tenants = @tenants.reject(&:construction?)
      # 販売先の集計対象は自社用テナントを除いたもの。一覧自体には自社用も表示する。
      @billable_tenants = @tenants.reject(&:internal?)
      @applications_by_tenant = SignupApplication.where.not(tenant_id: nil).index_by(&:tenant_id)
      @pending_applications = SignupApplication.where(status: "pending").order(created_at: :desc)
      @recent_inquiries = Inquiry.order(created_at: :desc).limit(20)
      @unnotified_inquiries_count = Inquiry.unnotified.count

      @active_count = @billable_tenants.count { |t| display_status(t) == :active }
      @suspended_count = @billable_tenants.count { |t| display_status(t) == :suspended }
      @cancelled_count = @billable_tenants.count { |t| display_status(t) == :cancelled }
      # MRR（税別）: 月払いは月額そのまま、年払いは年額を12で割った月換算
      # 自社用テナントは販売先の集計から除く。
      @mrr = @billable_tenants.sum do |t|
        next 0 unless display_status(t) == :active

        t.yearly? ? (YEARLY_PRICE / 12.0).round : MONTHLY_PRICE
      end
      # 版別の件数も販売先のみ（自社用は一覧には出すが件数には入れない）
      @construction_count = @billable_tenants.count(&:construction?)
      @general_count = @billable_tenants.count { |t| !t.construction? }
      @construction_internal_count = @construction_tenants.count(&:internal?)
      @general_internal_count = @general_tenants.count(&:internal?)
      # 今月の申込も、自社用テナントに紐づいた申込（自社のテスト申込等）は除く。
      # テナント未発行の見込み申込は販売先として数える。
      @signups_this_month = SignupApplication
        .where(created_at: Time.current.beginning_of_month..)
        .left_joins(:tenant)
        .where("tenants.id IS NULL OR tenants.internal = ?", false)
        .count
    end

    private

    def display_status(tenant)
      return :cancelled if tenant.contract_ended_at.present? || tenant.billing_cancelled?
      return :suspended if tenant.billing_suspended?
      return :none if tenant.billing_none?

      :active
    end
    helper_method :display_status
  end
end
