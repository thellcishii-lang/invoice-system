require "test_helper"

class TenantTest < ActiveSupport::TestCase
  test "default settings are applied on create" do
    tenant = Tenant.create!(name: "デフォルト確認株式会社")

    assert_equal "", tenant.document_number_prefix
    assert_equal "floor", tenant.tax_rounding
    assert_equal "exclusive", tenant.tax_display
  end

  test "name is required" do
    tenant = Tenant.new(name: "")

    assert_not tenant.valid?
    assert tenant.errors[:name].present?
  end

  test "html mail link key is stored encrypted and round-trips" do
    tenant = tenants(:one)
    assert_not tenant.html_mail_linked?
    assert_nil tenant.html_mail_link_key

    tenant.update!(html_mail_link_key: "hm_test_key_123")
    assert tenant.html_mail_linked?
    assert_equal "hm_test_key_123", tenant.reload.html_mail_link_key
    assert_not_includes tenant.html_mail_link_key_ciphertext, "hm_test_key_123"
  end

  test "html_mail_enabled defaults to off and can be switched on" do
    tenant = Tenant.create!(name: "スイッチ確認株式会社")

    assert_not tenant.html_mail_enabled?

    tenant.update!(html_mail_enabled: true)
    assert tenant.reload.html_mail_enabled?
  end

  test "fiscal_year_end_month defaults to March" do
    tenant = Tenant.create!(name: "決算月確認株式会社")

    assert_equal 3, tenant.fiscal_year_end_month
  end

  test "fiscal_year_end_month must be 1..12" do
    tenant = Tenant.new(name: "決算月確認株式会社", fiscal_year_end_month: 13)

    assert_not tenant.valid?
    assert tenant.errors[:fiscal_year_end_month].present?

    tenant.fiscal_year_end_month = 0
    assert_not tenant.valid?

    tenant.fiscal_year_end_month = 12
    assert tenant.valid?
  end

  test "fiscal year start month is the month after the closing month" do
    tenant = tenants(:one) # 決算月3月（既定）

    assert_equal 4, tenant.fiscal_year_start_month

    tenant.fiscal_year_end_month = 12
    assert_equal 1, tenant.fiscal_year_start_month

    tenant.fiscal_year_end_month = 6
    assert_equal 7, tenant.fiscal_year_start_month
  end

  test "fiscal_year_for puts a date in the year starting that fiscal year" do
    tenant = tenants(:one) # 決算月3月

    assert_equal 2026, tenant.fiscal_year_for(Date.new(2026, 4, 1))
    assert_equal 2026, tenant.fiscal_year_for(Date.new(2027, 3, 31))
    assert_equal 2025, tenant.fiscal_year_for(Date.new(2026, 3, 31))
  end

  test "fiscal_year_label shows the year and its range" do
    tenant = tenants(:one) # 決算月3月

    assert_equal "2026年度（2026年4月〜2027年3月）", tenant.fiscal_year_label(2026)

    tenant.fiscal_year_end_month = 12
    assert_equal "2026年度（2026年1月〜2026年12月）", tenant.fiscal_year_label(2026)

    tenant.fiscal_year_end_month = 6
    assert_equal "2026年度（2026年7月〜2027年6月）", tenant.fiscal_year_label(2026)
  end

  test "fiscal_year_range covers the 12 months of the period" do
    tenant = tenants(:one) # 決算月3月

    assert_equal Date.new(2026, 4, 1)..Date.new(2027, 3, 31), tenant.fiscal_year_range(2026)
  end

  test "out-of-range closing month falls back to March for calculations" do
    tenant = tenants(:one)
    tenant.fiscal_year_end_month = 13

    assert_not tenant.valid?
    assert_equal "2026年度（2026年4月〜2027年3月）", tenant.fiscal_year_label(2026)
  end
end
