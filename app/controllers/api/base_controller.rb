# Base controller for the inbound API window (/api/v1) — the window external
# apps and AIs connect to (代理店管理システムと同じ方式).
#
# Authentication is by API key (`Authorization: Bearer <token>`), not by the
# member session: the key identifies one tenant and every query in the API
# controllers is scoped to that tenant, so data can never leak across
# tenants. Keys carry scopes: GET endpoints need "read", POST endpoints need
# "write". While a tenant's api_enabled switch is off, its keys get a 403.
class Api::BaseController < ActionController::API
  include ActionController::HttpAuthentication::Token::ControllerMethods

  RATE_LIMIT = 120 # requests per minute per API key
  RATE_LIMIT_STORE = ActiveSupport::Cache::MemoryStore.new

  rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
  rescue_from ActiveRecord::RecordInvalid, with: :render_unprocessable

  before_action :authenticate_api_key
  before_action :require_tenant_active
  before_action :require_api_enabled

  rate_limit to: RATE_LIMIT, within: 1.minute,
             by: -> { current_api_key&.id || request.remote_ip },
             store: RATE_LIMIT_STORE,
             with: -> { render_error("rate_limited", "リクエストが多すぎます。しばらく待ってから再試行してください。", :too_many_requests) }

  private

  attr_reader :current_api_key

  def current_tenant
    current_api_key&.tenant
  end

  def authenticate_api_key
    @current_api_key = authenticate_with_http_token { |token| ApiKey.authenticate(token) }
    return render_error("unauthorized", "APIキーが無効です。", :unauthorized) unless @current_api_key

    @current_api_key.touch_last_used!
  end

  def require_api_enabled
    return if current_tenant&.api_enabled?

    render_error("api_disabled", "このテナントではAPI窓口が無効になっています。", :forbidden)
  end

  # A suspended/cancelled tenant cannot use the API window either.
  def require_tenant_active
    return unless current_tenant&.billing_blocked?

    render_error("tenant_suspended", "このテナントは現在ご利用を停止しています。", :forbidden)
  end

  def require_scope(scope)
    return true if current_api_key.allows?(scope)

    render_error("insufficient_scope", "このAPIキーには #{scope} 権限がありません。", :forbidden)
    false
  end

  def render_not_found
    render_error("not_found", "対象が見つかりません。", :not_found)
  end

  def render_unprocessable(exception)
    render_error("unprocessable", exception.record.errors.full_messages.join("、"), :unprocessable_entity)
  end

  def render_error(code, message, status)
    render json: { error: { code: code, message: message } }, status: status
  end
end
