class AddApiWindow < ActiveRecord::Migration[8.1]
  def change
    add_column :tenants, :api_enabled, :boolean, default: false, null: false

    create_table :api_keys do |t|
      t.references :tenant, null: false, foreign_key: true
      t.string :name, null: false
      t.string :token_digest, null: false
      t.string :prefix, null: false
      t.string :scopes, array: true, default: [], null: false
      t.string :status, default: "active", null: false
      t.datetime :last_used_at
      t.timestamps
    end
    add_index :api_keys, :token_digest, unique: true

    # 読み込み: AIや人が読み取らせる元資料（書き出しの写真・ファイル）。
    # 帳票に紐づけてシステム側に残す（どの下書きがどの資料から出来たか追える）。
    create_table :document_sources do |t|
      t.references :tenant, null: false, foreign_key: true
      t.references :document, null: false, foreign_key: true
      t.string :filename, null: false
      t.timestamps
    end
  end
end
