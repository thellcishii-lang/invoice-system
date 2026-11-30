class CreateSitePhotos < ActiveRecord::Migration[8.1]
  def change
    create_table :site_photo_folders do |t|
      t.references :tenant, null: false, foreign_key: true
      t.references :document, null: false, foreign_key: true
      t.string :name, null: false
      t.integer :position, null: false, default: 0

      t.timestamps
    end

    create_table :site_photos do |t|
      t.references :tenant, null: false, foreign_key: true
      t.references :document, null: false, foreign_key: true
      t.references :site_photo_folder, foreign_key: true
      t.text :comment
      t.integer :position, null: false, default: 0

      t.timestamps
    end
  end
end
