# API key management from the settings screen. The plain token is handed to
# the settings page exactly once, through the flash, right after issuance;
# afterwards only the prefix is visible.
class ApiKeysController < ApplicationController
  def create
    unless Current.tenant.api_enabled?
      return redirect_to setting_path, alert: "API窓口がオフのため、APIキーは発行できません。先に「AI-DXシステム」で窓口をオンにしてください。"
    end

    key, plain_token = ApiKey.issue(
      tenant: Current.tenant,
      name: api_key_params[:name].presence || "APIキー",
      scopes: selected_scopes
    )
    @issued_api_key_token = plain_token
    @issued_api_key_name = key.name

    respond_to do |format|
      # Turbo からの発行は、その場でキー一覧だけを差し替える（画面は動かない）。
      format.turbo_stream
      format.html do
        flash[:issued_api_key_token] = plain_token
        flash[:issued_api_key_name] = key.name
        redirect_to setting_path, notice: "APIキーを発行しました。下に表示されるキーはこの一度だけ表示されます。"
      end
    end
  rescue ActiveRecord::RecordInvalid => e
    redirect_to setting_path, alert: "APIキーを発行できませんでした: #{e.record.errors.full_messages.join('、')}"
  end

  def revoke
    key = Current.tenant.api_keys.find(params.expect(:id))
    key.revoke!
    redirect_to setting_path, notice: "APIキー「#{key.name}」を無効化しました。"
  end

  private

  def api_key_params
    params.fetch(:api_key, {}).permit(:name, scopes: [])
  end

  def selected_scopes
    scopes = Array(api_key_params[:scopes]).reject(&:blank?)
    scopes.presence || %w[ read ]
  end
end
