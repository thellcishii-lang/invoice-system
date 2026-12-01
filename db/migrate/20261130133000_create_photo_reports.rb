class CreatePhotoReports < ActiveRecord::Migration[8.1]
  def change
    create_table :photo_reports do |t|
      t.references :tenant, null: false, foreign_key: true
      t.references :document, null: false, foreign_key: true
      t.string :title, null: false, default: "写真報告書"
      t.string :layout, null: false, default: "grid"

      t.timestamps
    end

    create_table :photo_report_items do |t|
      t.references :photo_report, null: false, foreign_key: true
      t.references :site_photo, null: false, foreign_key: true
      t.integer :position, null: false, default: 0
      t.boolean :page_break, null: false, default: false

      t.timestamps
    end
  end
end
