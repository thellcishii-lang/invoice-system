class CreateInquiries < ActiveRecord::Migration[8.1]
  def change
    # LPの問い合わせフォームからの受付。メール通知が失敗しても埋もれないよう
    # 必ず保存し、通知済み時刻と失敗理由を残す（運営画面で未通知が分かる）。
    create_table :inquiries do |t|
      t.string :name, null: false
      t.string :company
      t.string :email, null: false
      t.text :message, null: false
      t.string :source
      t.datetime :notified_at
      t.text :mail_error
      t.timestamps
    end
    add_index :inquiries, :created_at
  end
end
