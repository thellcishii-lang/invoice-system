class Api::V1::ItemsController < Api::BaseController
  def index
    return unless require_scope(:read)

    items = current_tenant.items.where(active: true).includes(:item_category).order(:code)
    if params[:q].present?
      q = "%#{Item.sanitize_sql_like(params[:q].to_s)}%"
      items = items.where("name ILIKE :q OR code ILIKE :q", q: q)
    end
    render json: {
      items: items.limit(50).map { |item| item_payload(item) }
    }
  end

  def create
    return unless require_scope(:write)

    if (error = pre_save_error(item_params))
      return render_error("unprocessable", error, :unprocessable_entity)
    end

    item = current_tenant.items.create!(item_params)
    render json: { item: item_payload(item) }, status: :created
  end

  # 品目マスタの初期設定用：品目のリストを一括登録する。
  # body: { items: [ { name, unit_price, cost_price, unit, tax_rate, description, item_category_id }, ... ] }
  # 1件の失敗で全体を落とさない：作れたものは作り、失敗したものは failed に
  # 理由付きで返す。
  def bulk
    return unless require_scope(:write)

    created = []
    failed = []

    bulk_params.each_with_index do |entry, index|
      attrs = entry.to_h.symbolize_keys
      if (error = pre_save_error(attrs))
        failed << { index: index, name: attrs[:name].to_s, errors: [ error ] }
        next
      end

      item = current_tenant.items.build(attrs)
      if item.save
        created << item_payload(item)
      else
        failed << { index: index, name: attrs[:name].to_s, errors: item.errors.full_messages }
      end
    end

    render json: { items: created, failed: failed }, status: :ok
  end

  # 品目の分類を一括で付け替える。品目コードで指定する。
  # body: { items: [ { code, item_category_id }, ... ] }
  # 1件の失敗で全体を落とさない：付け替えられたものと失敗したものを分けて返す。
  def bulk_update
    return unless require_scope(:write)

    entries = params[:items]
    unless entries.is_a?(Array)
      return render_error("unprocessable", "itemsを指定してください。", :unprocessable_entity)
    end

    updated = []
    failed = []

    entries.each_with_index do |entry, index|
      attrs = entry.permit(:code, :item_category_id).to_h.symbolize_keys
      code = attrs[:code].to_s
      item = current_tenant.items.find_by(code: code)
      if item.nil?
        failed << { index: index, code: code, errors: [ "品目コード「#{code}」が見つかりません" ] }
        next
      end

      category = current_tenant.item_categories.find_by(id: attrs[:item_category_id])
      if category.nil?
        failed << { index: index, code: code,
                    errors: [ "分類が見つかりません（item_category_id: #{attrs[:item_category_id]}）" ] }
        next
      end

      if item.update(item_category: category)
        updated << item_payload(item)
      else
        failed << { index: index, code: code, errors: item.errors.full_messages }
      end
    end

    render json: { items: updated, failed: failed }, status: :ok
  end

  private

  def item_params
    # 品目コードは自動採番のため変更不可（strong parameters に含めない）
    params.expect(item: %i[ name unit_price cost_price unit tax_rate description active item_category_id ])
  end

  def bulk_params
    params.expect(items: [ %i[ name unit_price cost_price unit tax_rate description active item_category_id ] ])
  end

  # 保存前に分かる問題を、保存を試みる前に返す。
  # - 同じ名前が既にマスタにある：品目コード（I+6桁）は採番済みの番号を
  #   再利用しないため、重複登録でコードを浪費しないよう失敗にする。
  #   既存コードを添えるので、AIはそのまま既存品目を使える。
  # - 他テナントの分類ID：テナントをまたいだ紐付けはしない。
  def pre_save_error(attrs)
    if attrs[:name].present? && (existing = current_tenant.items.where(active: true, name: attrs[:name]).first)
      return "品名「#{attrs[:name]}」はすでに品目マスタにあります（コード：#{existing.code}）"
    end

    if attrs[:item_category_id].present? && !current_tenant.item_categories.exists?(attrs[:item_category_id])
      return "分類が見つかりません（item_category_id: #{attrs[:item_category_id]}）"
    end

    nil
  end

  def item_payload(item)
    {
      id: item.id, code: item.code, name: item.name, unit_price: item.unit_price,
      cost_price: item.cost_price, unit: item.unit, tax_rate: item.tax_rate,
      category: item.item_category&.path_name
    }
  end
end
