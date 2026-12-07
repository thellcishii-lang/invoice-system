require "test_helper"

class ItemCategoriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @tenant = tenants(:one)
  end

  test "creates a root category and a child category" do
    sign_in_as(users(:one))

    assert_difference("ItemCategory.count", 1) do
      post item_categories_path, params: { item_category: { name: "サービス" } }
    end
    root = ItemCategory.order(:id).last
    assert_nil root.parent_id

    assert_difference("ItemCategory.count", 1) do
      post item_categories_path, params: { item_category: { name: "保守", parent_id: root.id } }
    end
    child = ItemCategory.order(:id).last
    assert_equal root, child.parent
    assert_equal "サービス ＞ 保守", child.path_name
  end

  test "reorder rewrites sibling positions in the given order" do
    sign_in_as(users(:one))
    a = @tenant.item_categories.create!(name: "A工事", position: 0)
    b = @tenant.item_categories.create!(name: "B工事", position: 1)
    c = @tenant.item_categories.create!(name: "C工事", position: 2)

    post reorder_item_categories_path, params: { parent_id: nil, ids: [ c.id, a.id, b.id ] }, as: :json

    assert_response :success
    assert_equal [ 0, 1, 2 ], [ c.reload.position, a.reload.position, b.reload.position ]
  end

  test "reorder rejects an incomplete sibling set" do
    sign_in_as(users(:one))
    a = @tenant.item_categories.create!(name: "A工事", position: 0)
    @tenant.item_categories.create!(name: "B工事", position: 1)

    post reorder_item_categories_path, params: { parent_id: nil, ids: [ a.id ] }, as: :json

    assert_response :unprocessable_entity
    assert_equal 0, a.reload.position
  end

  test "rejects a cycle when a category is moved under its own child" do
    sign_in_as(users(:one))
    root = @tenant.item_categories.create!(name: "親")
    child = @tenant.item_categories.create!(name: "子", parent: root)

    patch item_category_path(root), params: { item_category: { name: "親", parent_id: child.id } }

    assert_response :unprocessable_entity
    assert_nil root.reload.parent_id
  end

  test "destroy deletes the whole subtree: child categories and their items" do
    sign_in_as(users(:one))
    root = @tenant.item_categories.create!(name: "親")
    child = @tenant.item_categories.create!(name: "子", parent: root)
    grandchild = @tenant.item_categories.create!(name: "孫", parent: child)
    items(:one).update!(item_category: child)
    items(:two).update!(item_category: grandchild)

    assert_difference("ItemCategory.count", -3) do
      assert_difference("Item.count", -2) do
        delete item_category_path(root)
      end
    end
    follow_redirect!
    assert_match(/この下の中分類・小分類2件・品目2件も一緒に、すべて削除しました/, response.body)
  end

  test "destroy deletes an item used in a document line and keeps the line" do
    sign_in_as(users(:one))
    category = @tenant.item_categories.create!(name: "材料")
    item = items(:one)
    item.update!(item_category: category)
    line = document_lines(:estimate_line)
    line.update!(item: item)

    delete item_category_path(category)

    assert_not Item.exists?(item.id)
    assert_nil line.reload.item_id, "帳票の行は残り、品目への紐付けだけ外れる"
    assert_equal "システム利用料", line.name
    assert_equal 39800, line.amount
  end

  test "items index filters by category including descendants, and by uncategorized" do
    sign_in_as(users(:one))
    root = @tenant.item_categories.create!(name: "サービス分類")
    child = @tenant.item_categories.create!(name: "保守分類", parent: root)
    items(:one).update!(item_category: child)
    items(:two).update!(item_category: root)

    get items_path(category: root.id)
    assert_response :success
    assert_match ERB::Util.html_escape(items(:one).name), response.body
    assert_match ERB::Util.html_escape(items(:two).name), response.body

    get items_path(category: child.id)
    assert_match ERB::Util.html_escape(items(:one).name), response.body
    assert_no_match ERB::Util.html_escape(items(:two).name), response.body

    get items_path(category: "none")
    assert_no_match ERB::Util.html_escape(items(:one).name), response.body
    assert_no_match ERB::Util.html_escape(items(:two).name), response.body
  end

  test "segments are auto-assigned per parent and build hierarchical codes" do
    root_a = @tenant.item_categories.create!(name: "A")
    root_b = @tenant.item_categories.create!(name: "B")
    child = @tenant.item_categories.create!(name: "A-1", parent: root_a)
    grandchild = @tenant.item_categories.create!(name: "A-1-1", parent: child)
    great = @tenant.item_categories.create!(name: "A-1-1-1", parent: grandchild)

    assert_equal "A001", root_a.full_code
    assert_equal "A002", root_b.full_code
    assert_equal "A001-001", child.full_code
    assert_equal "A001-001001001", great.full_code

    item = items(:one)
    item.update!(item_category: great)
    assert_equal "001", item.segment
    assert_equal "A001-001001001001", item.part_number
  end

  test "item segments are numbered within their category and never reused" do
    category = @tenant.item_categories.create!(name: "部品")
    first = @tenant.items.create!(name: "ネジA", unit_price: 10, tax_rate: "standard", item_category: category)
    second = @tenant.items.create!(name: "ネジB", unit_price: 20, tax_rate: "standard", item_category: category)
    assert_equal "001", first.segment
    assert_equal "002", second.segment
    assert_equal "#{category.full_code}002", second.part_number

    first.destroy!
    third = @tenant.items.create!(name: "ネジC", unit_price: 30, tax_rate: "standard", item_category: category)
    assert_equal "003", third.segment, "削除した品目の番号は再利用しない"

    other = @tenant.item_categories.create!(name: "材料")
    second.update!(item_category: other)
    assert_equal "001", second.reload.segment, "分類を変えたら新しい分類で採番し直す"
    assert_equal "#{other.full_code}001", second.part_number
  end

  test "segments are never reused after deletion" do
    first = @tenant.item_categories.create!(name: "最初")
    assert_equal "001", first.segment
    first.destroy!

    second = @tenant.item_categories.create!(name: "次")
    assert_equal "002", second.segment
  end

  test "moving a category to another parent reassigns its segment there" do
    root_a = @tenant.item_categories.create!(name: "A")
    root_b = @tenant.item_categories.create!(name: "B")
    @tenant.item_categories.create!(name: "B-1", parent: root_b)
    mover = @tenant.item_categories.create!(name: "移動", parent: root_a)
    assert_equal "001", mover.segment

    mover.update!(parent: root_b)

    assert_equal "002", mover.reload.segment
    assert_equal "A002-002", mover.full_code
  end

  test "uncategorized item part number is just the serial" do
    assert_equal items(:one).code.delete_prefix("I"), items(:one).part_number
  end

  test "item can be assigned to a category from the item form params" do
    sign_in_as(users(:one))
    category = @tenant.item_categories.create!(name: "物販")

    patch item_path(items(:one)), params: { item: { item_category_id: category.id } }

    assert_equal category, items(:one).reload.item_category
  end

  test "items index shows a delete link on each category node" do
    sign_in_as(users(:one))
    category = @tenant.item_categories.create!(name: "材料")
    items(:one).update!(item_category: category)

    get items_path

    assert_response :success
    assert_match(/分類「材料」を削除しますか？配下の品目1件も一緒に削除されます。/, response.body)
  end

  test "edit page delete confirm says the items are deleted together" do
    sign_in_as(users(:one))
    category = @tenant.item_categories.create!(name: "材料")
    items(:one).update!(item_category: category)

    get edit_item_category_path(category)

    assert_response :success
    assert_match(/分類「材料」を削除しますか？配下の品目1件も一緒に削除されます。/, response.body)
  end

  test "rename keeps the items in the category" do
    sign_in_as(users(:one))
    category = @tenant.item_categories.create!(name: "材料")
    items(:one).update!(item_category: category)

    patch item_category_path(category), params: { item_category: { name: "資材" } }

    assert_redirected_to items_path(category: category.id)
    assert_equal "資材", category.reload.name
    assert_equal category, items(:one).reload.item_category
  end

  test "items index delete confirm states the whole subtree scope" do
    sign_in_as(users(:one))
    root = @tenant.item_categories.create!(name: "材料")
    child = @tenant.item_categories.create!(name: "建材", parent: root)
    items(:one).update!(item_category: child)

    get items_path

    assert_response :success
    assert_match(/分類「材料」を削除しますか？この下の中分類・小分類1件と品目1件も一緒に、すべて削除されます。/, response.body)
  end

  test "edit page delete confirm states the whole subtree scope" do
    sign_in_as(users(:one))
    root = @tenant.item_categories.create!(name: "材料")
    child = @tenant.item_categories.create!(name: "建材", parent: root)
    items(:one).update!(item_category: child)

    get edit_item_category_path(root)

    assert_response :success
    assert_match(/分類「材料」を削除しますか？この下の中分類・小分類1件と品目1件も一緒に、すべて削除されます。/, response.body)
  end
end
