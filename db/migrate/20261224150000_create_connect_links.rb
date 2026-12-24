class CreateConnectLinks < ActiveRecord::Migration[8.1]
  def change
    # AI連携URL（期限付きリンク）。builder（じぶんでサイト作成）と同じ形:
    # URLをAIに渡すと、開いた先の本文に接続一式が入っている。
    # キーそのものはURLに入れず、リンクトークンのハッシュで探す。
    # 平文キーは本文表示用に一時的に置き、発行24時間・最初に開いて30分を
    # 過ぎたら消す。本文の表示期限が過ぎても、連携URLの続きパスでの
    # API接続はキーが無効化されるまで使える。
    create_table :connect_links do |t|
      t.references :api_key, null: false, foreign_key: true
      t.string :token_digest, null: false
      t.string :plain_api_key
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.timestamps
    end
    add_index :connect_links, :token_digest, unique: true
  end
end
