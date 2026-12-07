class AddInternalToTenants < ActiveRecord::Migration[8.1]
  def change
    # 自社用テナント（運営者のドッグフード用など）。販売先の集計（MRR・契約中件数）から除く。
    add_column :tenants, :internal, :boolean, default: false, null: false
  end
end
