require "test_helper"

class ActualOrdersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @tenant = tenants(:one)
    @tenant.update!(edition: "construction", site_photos_enabled: true)
    sign_in_as(users(:one))
    @estimate = documents(:estimate_one)
    @line = @estimate.document_lines.first
    @line.update!(cost_unit_price: 20_000) # 原価合計 20,000（数量1）
    @vendor = clients(:one)
  end

  test "index lists estimates with billed total and balance" do
    get actual_orders_path
    assert_response :success
    assert_match ERB::Util.html_escape(@estimate.title), response.body
    # 請求額は変換先の発行済み請求書（invoice_one: 48,100）から取る
    assert_match "48,100", response.body
    assert_match "未入力 1行", response.body
  end

  test "show renders lines with cost and vendor select" do
    get actual_order_path(@estimate)
    assert_response :success
    assert_match @line.name, response.body
    assert_match "20,000", response.body
    assert_match @vendor.name, response.body
  end

  test "update saves vendor and amount, and balance reflects it" do
    patch actual_order_path(@estimate), params: {
      orders: { @line.id.to_s => { vendor_id: @vendor.id, amount: "18,000" } }
    }
    assert_redirected_to actual_order_path(@estimate)

    order = @line.reload.actual_order
    assert_equal @vendor, order.vendor
    assert_equal 18_000, order.amount
    assert_equal 18_000, @estimate.actual_order_total
    assert_equal 0, @estimate.actual_order_unfilled_count

    get actual_orders_path
    assert_match "30,100", response.body # 収支 48,100 - 18,000
  end

  test "blank amount stays unfilled" do
    patch actual_order_path(@estimate), params: {
      orders: { @line.id.to_s => { vendor_id: "", amount: "" } }
    }
    assert_redirected_to actual_order_path(@estimate)
    assert_nil @line.reload.actual_order.amount
    assert_equal 1, @estimate.actual_order_unfilled_count
  end

  test "vendor from another tenant is not accepted" do
    other_client = clients(:two)
    patch actual_order_path(@estimate), params: {
      orders: { @line.id.to_s => { vendor_id: other_client.id, amount: "1000" } }
    }
    assert_redirected_to actual_order_path(@estimate)
    assert_nil @line.reload.actual_order.vendor
  end

  test "feature is gated to construction tenants with the option on" do
    @tenant.update!(site_photos_enabled: false)
    get actual_orders_path
    assert_redirected_to root_path
    get actual_order_path(@estimate)
    assert_redirected_to root_path
  end
end
