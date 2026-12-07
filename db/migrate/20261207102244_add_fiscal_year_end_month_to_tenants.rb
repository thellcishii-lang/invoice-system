class AddFiscalYearEndMonthToTenants < ActiveRecord::Migration[8.1]
  def change
    # 決算月（1〜12）。期首月 = 決算月 + 1（12月決算なら1月）。3月決算が最も多いので既定は3。
    add_column :tenants, :fiscal_year_end_month, :integer, default: 3, null: false
  end
end
