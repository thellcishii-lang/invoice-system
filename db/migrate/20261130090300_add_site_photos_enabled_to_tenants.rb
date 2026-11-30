class AddSitePhotosEnabledToTenants < ActiveRecord::Migration[8.1]
  def change
    add_column :tenants, :site_photos_enabled, :boolean, null: false, default: false
  end
end
