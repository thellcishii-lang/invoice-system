# AI連携URL（公開・ログイン不要、期限付きリンク）。builderと同じ形。
# GET /connect/{token}（/api/v1/connect/{token} でも同じ）
# AI連携URL発行時に出るURLをAIに渡すと、開いた先に接続一式が全部入っている。
# キーそのものはURLに入れず、リンクトークンのハッシュで探す。AIが
# URLを事前取得／複数回開いても消費されないよう、最初に開いてから30分は
# 再表示でき、猶予・発行24時間を過ぎたら平文キーを消す。プレーンテキストで返す。
# 続きにパスを付けたAPI呼び出し（/connect/{token}/setup-status 等）は
# Api::BaseController 側でリンクトークン認証する（ヘッダー不要）。
class ConnectLinksController < ApplicationController
  allow_unauthenticated_access only: :show

  def show
    response.set_header("Cache-Control", "no-store")
    response.set_header("X-Robots-Tag", "noindex")

    link = ConnectLink.find_by_token(params[:token])
    return render_gone(:not_found) unless link

    state = link.state
    if state != :ok
      link.expire_plain_if_needed!
      return render_gone(state)
    end

    link.update_column(:used_at, Time.current) if link.used_at.blank?

    # 本文の冒頭に setup-status の内容（接続確認・現状）をそのまま含める。
    # 続きパスを叩けないAIでも、開いた時点で現状が分かる。
    # AI窓口OFF・利用停止中なら現状は載せず、接続一式だけ返す（builderと同じ）。
    tenant = link.api_key.tenant
    status = nil
    if tenant.api_enabled? && !tenant.billing_blocked?
      status = AiSetupStatus.build(tenant: tenant, api_key: link.api_key)
    end

    render plain: link.body(base_url: request.base_url, token: params[:token], status: status),
           content_type: "text/plain; charset=utf-8"
  end

  private

  def render_gone(state)
    render plain: ConnectLink.gone_body(state),
           content_type: "text/plain; charset=utf-8",
           status: :gone
  end
end
