class Api::V1::ItemCategoriesController < Api::BaseController
  # 分類ツリーの初期設定用：分類のツリーを一括登録する。
  # body: { categories: [ { name, children: [ { name }, ... ] } ] }
  # 1件の失敗で全体を落とさない：作れたものは作り、失敗したものは failed に
  # 理由付きで返す。子のコードは親の下で自動採番される。
  def bulk
    return unless require_scope(:write)

    entries = params[:categories]
    unless entries.is_a?(Array)
      return render_error("unprocessable", "categoriesを指定してください。", :unprocessable_entity)
    end

    created = []
    failed = []

    entries.each_with_index do |entry, index|
      attrs = entry.permit(:name, children: [ :name ]).to_h.symbolize_keys
      children_attrs = Array(attrs.delete(:children)).map { |c| c.to_h.symbolize_keys }

      root = current_tenant.item_categories.build(name: attrs[:name])
      if root.save
        child_payloads = []
        children_attrs.each_with_index do |child_attrs, child_index|
          child = root.children.build(name: child_attrs[:name], tenant: current_tenant)
          if child.save
            child_payloads << category_payload(child)
          else
            failed << { index: index, child_index: child_index, name: child_attrs[:name].to_s,
                        errors: child.errors.full_messages }
          end
        end
        created << category_payload(root, child_payloads)
      else
        failed << { index: index, name: attrs[:name].to_s, errors: root.errors.full_messages }
      end
    end

    render json: { categories: created, failed: failed }, status: :ok
  end

  private

  def category_payload(category, children = nil)
    children ||= category.children.ordered.map { |child| category_payload(child) }
    { id: category.id, code: category.full_code, name: category.name,
      parent_id: category.parent_id, children: children }
  end
end
