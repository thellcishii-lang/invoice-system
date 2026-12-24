# AI連携URL（期限付きリンク）。builder（じぶんでサイト作成）と同じ形。
#
# AI連携URLを発行するとURLが出て、そのURLをAIに渡すと開いた先に
# 接続一式（APIベースURL・認証ヘッダー・最初に叩く先・ガイド）が全部入っている。
# キーそのものはURLに入れず、リンク用トークンのハッシュを置く。
# 平文キーは、発行24時間・最初に開いてから猶予（30分）を過ぎたら消す。
# AIがURLを事前取得／複数回開くことがあり、一度開いたら即失効だと
# 本番の読み取り前に消費されて「リンクが切れてる」になるため、猶予内は再表示できる。
#
# 本文の表示期限が過ぎても、連携URL自体をAPIベースURLにした続きパス
# （/connect/{token}/setup-status 等、ヘッダー不要）での接続は、
# 紐づくキーが無効化されるまで使える。キー無効化で連携URLも止まる。
class ConnectLink < ApplicationRecord
  TTL = 24.hours # 発行から24時間
  GRACE = 30.minutes # 最初に開いてから30分は再表示できる
  MANUAL_URL = "https://xn--xcke3b8fvf4865a1zhxj3amx2arvc.com/ai-manual/".freeze

  belongs_to :api_key

  validates :token_digest, presence: true, uniqueness: true
  validates :expires_at, presence: true

  # 発行して [link, plain_token] を返す。平文トークンはここでしか得られない。
  def self.issue(api_key:, plain_api_key:)
    plain_token = SecureRandom.hex(32) # 32バイトのhex（64文字）
    link = create!(
      api_key: api_key,
      token_digest: digest(plain_token),
      plain_api_key: plain_api_key,
      expires_at: TTL.from_now
    )
    [ link, plain_token ]
  end

  # リンクトークンは32バイトのhex（64文字）。形が合わないものは探しに行かない。
  def self.token_format?(token)
    token.is_a?(String) && token.match?(/\A[0-9a-f]{64}\z/)
  end

  def self.find_by_token(token)
    return nil unless token_format?(token)

    find_by(token_digest: digest(token))
  end

  def self.digest(token)
    Digest::SHA256.hexdigest(token)
  end

  # 本文を開けるかどうか。:ok / :used（猶予超過）/ :expired（24時間超過）/
  # :revoked（キー無効化）/ :not_found（平文がもう無い）
  def state(now = Time.current)
    return :revoked unless api_key.active?
    return :used if used_at.present? && now > used_at + GRACE
    return :expired if now > expires_at
    return :not_found if plain_api_key.blank?

    :ok
  end

  # 猶予・期限を過ぎたら平文キーを消して残さない。
  def expire_plain_if_needed!(now = Time.current)
    return if plain_api_key.blank?
    return if state(now) == :ok

    update_column(:plain_api_key, nil)
  end

  # AIがURLを開いた先で読む接続一式。プレーンテキストで、そのまま読める形。
  # 認証ヘッダーを付けられないAIでも繋がるよう、AI連携URL自体を
  # APIベースURLにする。例: GET {base}/connect/{token}/setup-status（ヘッダー不要）
  # 冒頭に setup-status の内容（接続確認・現状）をそのまま載せる。
  def body(base_url:, token:, status: nil)
    base = "#{base_url}/connect/#{token}"
    lines = [
      *AiSetupStatus.lines(status),
      "見積・請求書システムに接続してください。",
      "",
      "取扱説明（最初に読んでください）: #{MANUAL_URL}",
      "APIベースURL: #{base}",
      "このベースURLの続きにパスを付けて叩いてください。認証ヘッダーは不要です（URL自体が鍵です）。",
      "",
      "まず GET #{base}/setup-status を叩いて接続を確認してください。",
      "書類一覧は GET #{base}/documents です。以後のAPIも同じく、ベースURLの続きにパスを付けてください（/ping、/manual、/clients、/items、/documents など）。",
      "",
      "ヘッダーを付けられる環境では、代わりに APIベースURL #{base_url}/api/v1 に認証ヘッダー Authorization: Bearer #{plain_api_key} を付けて叩いても同じです（X-AI-Key: #{plain_api_key} でも可）。",
      "確認できたら、取扱説明と GET #{base}/manual を読んで、現状を報告してください。",
      "",
      "※このAI連携URLは、最初に開いてから30分以内なら何度でも開けます。上のAPIベースURLを控えてください。30分を過ぎるとこの本文は表示されなくなりますが、ベースURLでの接続はキーが無効化されるまで使えます。"
    ]
    lines.join("\n") + "\n"
  end

  # 開けなかったときの本文（AIにも人にも分かる形）。
  def self.gone_body(state)
    reason =
      case state
      when :used
        "このAI連携URLは、最初に開いてから30分を過ぎているため、もう表示できません。"
      when :expired
        "このAI連携URLは期限切れです（発行から24時間）。"
      when :revoked
        "このAI連携URLは無効化されています。"
      else
        "このAI連携URLは見つかりませんでした。URLが途中で切れていないか確認してください。"
      end
    [
      reason,
      "接続するには、管理画面の「AI-DXシステム」でAI連携URLを新しく発行し、AIに渡してください。"
    ].join("\n") + "\n"
  end
end
