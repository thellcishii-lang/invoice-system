class Api::V1::PingsController < Api::BaseController
  def show
    return unless require_scope(:read)

    render json: {
      ok: true,
      tenant: { id: current_tenant.id, name: current_tenant.name },
      scopes: current_api_key.scopes
    }
  end
end
