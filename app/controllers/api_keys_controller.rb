# AI連携URLの発行・無効化（設定画面から）。builderと同じ形で、画面に出るのは
# AI連携URL1つだけ。キー平文は画面に出さず、連携URLを開いた本文の中にだけ
# 一時的に置く（ConnectLink）。無効化すると連携URLでの接続も止まる。
class ApiKeysController < ApplicationController
  def create
    unless Current.tenant.api_enabled?
      return redirect_to setting_path, alert: "API窓口がオフのため、AI連携URLは発行できません。先に「AI-DXシステム」で窓口をオンにしてください。"
    end

    key, plain_token = ApiKey.issue(
      tenant: Current.tenant,
      name: api_key_params[:name].presence || "AI連携URL",
      scopes: selected_scopes
    )
    _link, link_token = ConnectLink.issue(api_key: key, plain_api_key: plain_token)
    @issued_connect_url = "#{request.base_url}/connect/#{link_token}"
    @issued_api_key_name = key.name

    respond_to do |format|
      # Turbo からの発行は、その場で一覧だけを差し替える（画面は動かない）。
      format.turbo_stream
      format.html do
        flash[:issued_connect_url] = @issued_connect_url
        flash[:issued_api_key_name] = key.name
        redirect_to setting_path, notice: "AI連携URLを発行しました。下のURLをそのままコピーして、あなたのAIに渡してください。"
      end
    end
  rescue ActiveRecord::RecordInvalid => e
    redirect_to setting_path, alert: "AI連携URLを発行できませんでした: #{e.record.errors.full_messages.join('、')}"
  end

  def revoke
    key = Current.tenant.api_keys.find(params.expect(:id))
    key.revoke!
    redirect_to setting_path, notice: "AI連携URL「#{key.name}」を無効化しました。このURLでの接続も止まります。"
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
