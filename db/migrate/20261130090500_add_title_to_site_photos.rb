class AddTitleToSitePhotos < ActiveRecord::Migration[8.1]
  def change
    add_column :site_photos, :title, :string
  end
end
