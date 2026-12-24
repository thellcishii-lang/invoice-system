class Api::V1::ManualsController < Api::BaseController
  # 使い方（AI-DXの作法と要点）。連携したらAIはまずここを読んで、
  # 手動で取扱説明を読み込みに保存する必要はない。
  def show
    return unless require_scope(:read)

    render json: { manual: MANUAL }
  end

  MANUAL = <<~TEXT
    見積・請求書システム AI-DX 使い方（AI向け）

    ■ 接続
    - 利用者から渡されるのはAI連携URL（/connect/{token}）1つ。そのURL自体がAPIベースURLで、続きにパスを付けて叩く（例: GET {連携URL}/setup-status、GET {連携URL}/documents）。認証ヘッダーは不要。
    - 連携URLを開いた本文の冒頭に接続確認と現状（テナント・書類数など）が書いてある。本文は発行24時間・最初に開いて30分以内だけ表示されるが、続きパスでの接続はキーが無効化されるまで使える。
    - ヘッダーを付けられる環境では、代わりに /api/v1 の続きにパスを付け、認証ヘッダー「Authorization: Bearer （APIキー）」を付けても同じ（「X-AI-Key: （APIキー）」でも可）。scopes: read / write。120 req/min。
    - まず GET {連携URL}/setup-status（ヘッダー認証なら GET /api/v1/setup-status）で接続確認。GET {連携URL}/ping でも確認できる。
    - この使い方自体が GET {連携URL}/manual（ヘッダー認証なら GET /api/v1/manual）でいつでも読める。連携したらまずここを読むこと。
    - 連携URLが渡されていない場合は、勝手に進めず、利用者に「設定画面でAPI窓口をオンにして、AI連携URLを発行して渡してください」と伝えること。

    ■ AIの作法（必ず守ること）
    1. 読む前に、まず保存する。利用者が写真やファイルを見せたら、内容を読む前に、対象の帳票の「読み込み」へ保存する（POST /api/v1/documents/:document_id/sources）。保存先の帳票がまだ無い場合は、先に下書きの器を作ってから保存する。資料はチャットの中に流さず、必ずシステムに残す。
    2. 作る前に、読みを確かめる。作る前に「こんな内容？」と読みを示し、利用者の言葉で訂正を受けてから作る。
    3. 作るのは下書きまで。作成は必ず下書き（draft）で止め、確認画面のURLを返す。発行はしない。
    4. 送る・発行するのは、利用者が「送って」「発行して」と言った時だけ。発行済みの帳票は編集しない。

    ■ 顧客情報の扱い
    - 顧客の連絡先（電話・メール・住所・郵便番号・担当者・FAX・支払条件・登録番号）は読めない。顧客は id・name・name_kana のみ。API経由のPDFも顧客連絡先を伏せた版が返る。
    - 帳票の作成は client_id 指定だけ。送信先は顧客マスタに登録済みのアドレスだけをサーバー側で解決し、レスポンスには含まない。AI窓口からは任意のアドレスを指定して送れない。顧客登録も名前だけ（連絡先は人が画面で登録する）。

    ■ 合計・金額
    - 合計はシステムの計算をそのまま報告する。自分で計算し直さない。

    ■ 主なエンドポイント（パスは連携URLの続き、または /api/v1 の続き。以下は /api/v1 形で書く）
    - GET /api/v1/clients, POST /api/v1/clients（顧客の検索・登録）
    - GET /api/v1/items?q=キーワード（品目マスタ。item_id・単価・原価を使う）
    - GET /api/v1/documents, POST /api/v1/documents（作成は下書き。lines に item_id 可）
    - PATCH /api/v1/documents/:id（下書きのみ。明細は全置換）
    - POST /api/v1/documents/:id/duplicate（複製＝型A）
    - POST /api/v1/documents/:id/issue（発行）, GET /api/v1/documents/:id.pdf（PDF）
    - POST /api/v1/documents/:id/deliver（送信。「送って」の時だけ）
    - POST /api/v1/documents/:id/sources（読み込みにファイルを保存）
    - POST /api/v1/documents/:id/site_photos（現場写真の保存）
    - POST /api/v1/photo_reports（写真報告書）

    ■ 印鑑画像の背景
    - 印鑑の背景はアップロード時に自動で抜くが、ざっくりした仕上がり。写真の影が残ることがある。
    - きれいに抜くには、画像ソフトで背景を抜いたPNGを使うよう利用者に案内すること。

    ■ 詳しい取扱説明
    - https://見積・請求書システム.com/ai-manual/
  TEXT
end
