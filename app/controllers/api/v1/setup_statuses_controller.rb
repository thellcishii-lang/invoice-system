class Api::V1::SetupStatusesController < Api::BaseController
  # 接続確認と現状（テナント・書類数・最近の書類・残っていること）。
  # AI連携URLの続きパス（/connect/{token}/setup-status）でも、
  # ヘッダー認証（/api/v1/setup-status）でも同じ内容を返す。
  def show
    return unless require_scope(:read)

    render json: AiSetupStatus.build(tenant: current_tenant, api_key: current_api_key)
  end
end
