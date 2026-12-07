require "test_helper"

class ItemsControllerTest < ActionDispatch::IntegrationTest
  test "redirects to login when unauthenticated" do
    get items_path

    assert_redirected_to new_session_path
  end

  test "index shows only own tenant items" do
    sign_in_as(users(:one))

    get items_path

    assert_response :success
    assert_match ERB::Util.html_escape(items(:one).name), response.body
    assert_no_match ERB::Util.html_escape(items(:other_tenant).name), response.body
  end

  test "creates an item with an auto-assigned code" do
    sign_in_as(users(:one))

    assert_difference("Item.count", 1) do
      post items_path, params: { item: {
        name: "新規品目", unit_price: 1200, unit: "個", tax_rate: "reduced"
      } }
    end

    item = Item.order(:id).last
    assert_redirected_to item_path(item)
    assert_equal tenants(:one), item.tenant
    # fixture: tenant one already uses I000001, I000002
    assert_equal "I000003", item.code
    assert_equal "reduced", item.tax_rate
  end

  test "cannot show another tenant's item" do
    sign_in_as(users(:one))

    get item_path(items(:other_tenant))

    assert_response :not_found
  end

  test "cannot edit another tenant's item" do
    sign_in_as(users(:one))

    get edit_item_path(items(:other_tenant))

    assert_response :not_found
  end

  test "cannot update another tenant's item" do
    sign_in_as(users(:one))

    patch item_path(items(:other_tenant)), params: { item: { name: "乗っ取り品目" } }

    assert_response :not_found
    assert_equal "工事作業費", items(:other_tenant).reload.name
  end

  test "cannot destroy another tenant's item" do
    sign_in_as(users(:one))

    assert_no_difference("Item.count") do
      delete item_path(items(:other_tenant))
    end

    assert_response :not_found
    assert Item.exists?(items(:other_tenant).id)
  end

  test "updates own item without changing its code" do
    sign_in_as(users(:one))

    patch item_path(items(:one)), params: { item: { name: "変更後の品目", code: "I999999" } }

    assert_redirected_to item_path(items(:one))
    item = items(:one).reload
    assert_equal "変更後の品目", item.name
    assert_equal "I000001", item.code
  end

  test "destroys own item" do
    sign_in_as(users(:one))

    assert_difference("Item.count", -1) do
      delete item_path(items(:one))
    end
    assert_redirected_to items_path
  end

  test "updates cost_price via JSON for the inline cost input" do
    sign_in_as(users(:one))

    patch item_path(items(:one), format: :json), params: { item: { cost_price: 2500 } }, as: :json

    assert_response :success
    assert_equal 2500, items(:one).reload.cost_price
  end

  test "JSON update accepts a blank cost price" do
    sign_in_as(users(:one))
    items(:one).update!(cost_price: 1000)

    patch item_path(items(:one), format: :json), params: { item: { cost_price: "" } }, as: :json

    assert_response :success
    assert_nil items(:one).reload.cost_price
  end

  test "JSON update rejects another tenant's item" do
    sign_in_as(users(:one))

    patch item_path(items(:other_tenant), format: :json), params: { item: { cost_price: 1 } }, as: :json

    assert_response :not_found
    assert_nil items(:other_tenant).reload.cost_price
  end

  test "index renders inline cost inputs and the category accordion" do
    sign_in_as(users(:one))
    items(:one).update!(cost_price: 2500)
    root = tenants(:one).item_categories.create!(name: "材料")
    tenants(:one).item_categories.create!(name: "建材", parent: root)

    get items_path

    assert_response :success
    # 原価インライン入力: 既存の原価が入っている
    assert_match(/value="2500" data-inline-cost-target="input"/, response.body)
    # アコーディオン: ツリー用コントローラと ▸/▾ ボタン、子は初期状態で折りたたみ
    assert_match(/data-controller="category-sort category-tree"/, response.body)
    assert_match(/data-action="click->category-tree#toggle"/, response.body)
    assert_match(/data-category-children="#{root.id}" class="hidden"/, response.body)
  end

  test "index expands the selected category and its ancestors" do
    sign_in_as(users(:one))
    root = tenants(:one).item_categories.create!(name: "材料")
    child = tenants(:one).item_categories.create!(name: "建材", parent: root)

    get items_path(category: child.id)

    assert_response :success
    assert_no_match(/data-category-children="#{root.id}" class="hidden"/, response.body)
    assert_match(/aria-expanded="true"/, response.body)
  end

  test "edit page has a delete button" do
    sign_in_as(users(:one))

    get edit_item_path(items(:one))

    assert_response :success
    assert_match(/この品目を削除しますか？/, response.body)
  end

  test "show displays cost price and gross profit" do
    sign_in_as(users(:one))
    items(:one).update!(cost_price: 2500)

    get item_path(items(:one))

    assert_response :success
    assert_match(/原価/, response.body)
    assert_match(/2,500円/, response.body)
    assert_match(/37,300円/, response.body)
    assert_match(/93\.7%/, response.body)
  end
end
