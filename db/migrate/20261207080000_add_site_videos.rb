class AddSiteVideos < ActiveRecord::Migration[8.1]
  def change
    # 動画100本枠（月額1,000円）の追加オプション。OFFなら現場写真オプション内に10本まで。
    add_column :tenants, :site_videos_100_enabled, :boolean, default: false, null: false

    create_table :site_videos do |t|
      t.references :tenant, null: false, foreign_key: true
      t.references :document, null: false, foreign_key: true
      t.string :title
      t.text :comment
      t.timestamps
    end

    # 写真報告書に動画も入れられるようにする（写真と動画のどちらか一方）。
    add_reference :photo_report_items, :site_video, foreign_key: true
  end
end
