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

  # AI窓口からは顧客の連絡先を読めないようにする。返すのは見積書に載る
  # 名前（と読みがな）と、見積作成時に指定するIDだけ。電話番号・メール
  # アドレス・住所・担当者名・支払条件・登録番号・FAXは返さない。
  # 見積の送信先メールアドレスも、窓口側で解決するためAIは知らなくてよい
  # （DocumentsController#deliver を参照）。
  def client_payload(client)
    {
      id: client.id, name: client.name, name_kana: client.name_kana
    }
  end
end
