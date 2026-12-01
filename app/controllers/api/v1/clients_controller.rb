class Api::V1::ClientsController < Api::BaseController
  def index
    return unless require_scope(:read)

    clients = current_tenant.clients.where(archived: false).order(:id)
    if params[:q].present?
      q = "%#{Client.sanitize_sql_like(params[:q].to_s)}%"
      clients = clients.where("name ILIKE :q OR name_kana ILIKE :q", q: q)
    end
    render json: { clients: clients.limit(50).map { |c| client_payload(c) } }
  end

  def show
    return unless require_scope(:read)

    render json: { client: client_payload(current_tenant.clients.find(params.expect(:id))) }
  end

  def create
    return unless require_scope(:write)

    client = current_tenant.clients.create!(client_params)
    render json: { client: client_payload(client) }, status: :created
  end

  private

  def client_params
    params.expect(client: %i[name name_kana postal_code address phone fax_number email contact_person payment_terms registration_number])
  end

  def client_payload(client)
    {
      id: client.id, name: client.name, name_kana: client.name_kana,
      postal_code: client.postal_code, address: client.address,
      phone: client.phone, email: client.email, contact_person: client.contact_person
    }
  end
end
