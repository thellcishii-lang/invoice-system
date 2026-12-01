class Api::V1::ItemsController < Api::BaseController
  def index
    return unless require_scope(:read)

    items = current_tenant.items.where(active: true).includes(:item_category).order(:code)
    if params[:q].present?
      q = "%#{Item.sanitize_sql_like(params[:q].to_s)}%"
      items = items.where("name ILIKE :q OR code ILIKE :q", q: q)
    end
    render json: {
      items: items.limit(50).map do |item|
        {
          id: item.id, code: item.code, name: item.name, unit_price: item.unit_price,
          cost_price: item.cost_price, unit: item.unit, tax_rate: item.tax_rate,
          category: item.item_category&.path_name
        }
      end
    }
  end
end
