class Api::V1::DocumentsController < Api::BaseController
  def index
    return unless require_scope(:read)

    documents = current_tenant.documents.includes(:client).order(issue_date: :desc, id: :desc)
    documents = documents.where(kind: params[:kind]) if Document.kinds.key?(params[:kind].to_s)
    documents = documents.where(status: params[:status]) if Document.statuses.key?(params[:status].to_s)
    if params[:q].present?
      q = "%#{Document.sanitize_sql_like(params[:q].to_s)}%"
      documents = documents.left_joins(:client)
                           .where("documents.title ILIKE :q OR documents.number ILIKE :q OR clients.name ILIKE :q", q: q)
    end
    render json: { documents: documents.limit(50).map { |d| document_payload(d) } }
  end

  def show
    return unless require_scope(:read)

    document = current_tenant.documents.includes(:client, :document_lines, document_sources: { file_attachment: :blob }).find(params.expect(:id))
    if params[:format] == "pdf"
      # GET /api/v1/documents/:id.pdf — 印刷画面と同じレイアウトのPDFを返す。
      # 読み取り専用なので read 権限でよい。ファイル名は帳票種別_番号.pdf。
      # AI窓口経由のPDFは顧客連絡先を伏せた版を返す（正規PDFはWeb/メール添付）。
      return send_data DocumentPdf.new(document, mask_client_contact: true).render,
                       filename: "#{document.kind_label}_#{document.number}.pdf",
                       type: "application/pdf", disposition: "attachment"
    end
    render json: { document: document_payload(document, detail: true) }
  end

  # Creates a document as a DRAFT, always. Issuing is done with the issue
  # endpoint below (only after the user explicitly asked for it — see the
  # AI manual), or by the deliver endpoint when sending.
  def create
    return unless require_scope(:write)

    attrs = params.expect(document: [ :kind, :title, :issue_date, :due_date, :notes, :order_type, :client_id, :client_name,
                                      { lines: [ [ :item_id, :name, :quantity, :unit, :unit_price, :cost_unit_price, :tax_rate, :text_only ] ] } ])
    client = resolve_client!(attrs)
    document = current_tenant.documents.build(
      kind: attrs[:kind], client: client, title: attrs[:title],
      issue_date: attrs[:issue_date].presence || Date.current, due_date: attrs[:due_date],
      notes: attrs[:notes], order_type: attrs[:order_type], status: :draft
    )
    Array(attrs[:lines]).each do |line|
      item = line[:item_id].present? ? current_tenant.items.find_by(id: line[:item_id]) : nil
      document.document_lines.build(
        item: item, name: line[:name], quantity: line[:quantity] || 1, unit: line[:unit],
        unit_price: line[:unit_price] || item&.unit_price || 0,
        cost_unit_price: line[:cost_unit_price] || item&.cost_price || 0,
        tax_rate: line[:tax_rate] || item&.tax_rate || "standard",
        text_only: ActiveModel::Type::Boolean.new.cast(line[:text_only]) == true
      )
    end
    document.save!
    document.recalculate_totals!
    render json: { document: document_payload(document, detail: true) }, status: :created
  end

  # Edits a DRAFT document (複製後の「変更はこの部分」や、書き出しからの作成の
  # 仕上げに使う). lines を渡すと明細は丸ごと差し替え。発行済みは変更しない。
  def update
    return unless require_scope(:write)

    document = current_tenant.documents.find(params.expect(:id))
    unless document.draft?
      return render_error("unprocessable", "発行済みの帳票は変更できません。下書きの帳票だけ変更できます。", :unprocessable_entity)
    end

    attrs = params.expect(document: [ :title, :issue_date, :due_date, :notes, :client_id, :client_name,
                                      { lines: [ [ :item_id, :name, :quantity, :unit, :unit_price, :cost_unit_price, :tax_rate, :text_only ] ] } ])
    updates = {}
    updates[:title] = attrs[:title] if attrs.key?(:title)
    updates[:issue_date] = attrs[:issue_date] if attrs.key?(:issue_date)
    updates[:due_date] = attrs[:due_date] if attrs.key?(:due_date)
    updates[:notes] = attrs[:notes] if attrs.key?(:notes)
    if attrs[:client_id].present?
      updates[:client] = current_tenant.clients.find(attrs[:client_id])
    elsif attrs[:client_name].present?
      updates[:client] = find_or_create_client!(attrs[:client_name])
    end
    document.assign_attributes(updates) if updates.any?

    if attrs[:lines].present?
      document.document_lines.destroy_all
      Array(attrs[:lines]).each do |line|
        item = line[:item_id].present? ? current_tenant.items.find_by(id: line[:item_id]) : nil
        document.document_lines.build(
          item: item, name: line[:name], quantity: line[:quantity] || 1, unit: line[:unit],
          unit_price: line[:unit_price] || item&.unit_price || 0,
          cost_unit_price: line[:cost_unit_price] || item&.cost_price || 0,
          tax_rate: line[:tax_rate] || item&.tax_rate || "standard",
          text_only: ActiveModel::Type::Boolean.new.cast(line[:text_only]) == true
        )
      end
    end
    document.save!
    document.recalculate_totals!
    render json: { document: document_payload(document.reload, detail: true) }
  end

  # 「あの帳票とほぼ同じ内容で、この人で作って」のための複製。常に下書きで作る。
  def duplicate
    return unless require_scope(:write)

    original = current_tenant.documents.find(params.expect(:id))
    copy = original.duplicate!
    updates = {}
    if params[:client_id].present?
      updates[:client] = current_tenant.clients.find(params[:client_id])
    elsif params[:client_name].present?
      updates[:client] = find_or_create_client!(params[:client_name])
    end
    updates[:title] = params[:title] if params[:title].present?
    copy.update!(updates) if updates.any?
    render json: { document: document_payload(copy, detail: true) }, status: :created
  end

  # Issues a DRAFT without sending any email. Callers must only call this
  # after the user explicitly asked to issue (see the AI manual) — never
  # on the AI's own initiative. Already-issued documents are rejected
  # with 422, same guard as the update endpoint.
  def issue
    return unless require_scope(:write)

    document = current_tenant.documents.find(params.expect(:id))
    unless document.draft?
      return render_error("unprocessable", "発行済みの帳票です。", :unprocessable_entity)
    end

    document.update!(status: :issued)
    render json: { document: document_payload(document.reload) }
  end

  # Sends the document by email (through HTMLメール when the tenant is
  # linked). Drafts are issued first. Callers must only call this after the
  # user explicitly asked to send (see the AI manual).
  def deliver
    return unless require_scope(:write)

    document = current_tenant.documents.find(params.expect(:id))
    # AI窓口からは任意のアドレスに送れない。宛先は顧客マスタに
    # 登録済みのメールアドレスだけ（サーバー側で解決する）。
    if %i[email recipient to cc bcc].any? { |k| params[k].present? }
      return render_error("recipient_not_allowed",
                          "AI窓口からは宛先アドレスを指定できません。送信先は顧客マスタに登録済みのアドレスだけです。",
                          :unprocessable_entity)
    end
    recipient = document.client.email
    if recipient.blank?
      return render_error("unprocessable",
                          "顧客マスタにメールアドレスが登録されていません。人に顧客マスタへ登録してもらってください。",
                          :unprocessable_entity)
    end

    delivery = document.attempt_delivery!(channel: "email", recipient: recipient)
    if delivery&.sent?
      # delivered_to（送信先メールアドレス）は返さない。AI窓口からは
      # 顧客の連絡先を読めないようにするため。送信先は窓口側で解決済み。
      render json: { document: document_payload(document.reload), delivery_id: delivery.id }
    else
      render_error("delivery_failed", "送信できませんでした: #{delivery&.error_message}", :unprocessable_entity)
    end
  end

  private

  def resolve_client!(attrs)
    if attrs[:client_id].present?
      current_tenant.clients.find(attrs[:client_id])
    elsif attrs[:client_name].present?
      find_or_create_client!(attrs[:client_name])
    else
      raise ActiveRecord::RecordNotFound, "client_id か client_name が必要です"
    end
  end

  def find_or_create_client!(name)
    current_tenant.clients.find_or_create_by!(name: name.to_s.strip)
  end

  def document_payload(document, detail: false)
    payload = {
      id: document.id, kind: document.kind, kind_label: document.kind_label,
      number: document.number, title: document.title, status: document.status,
      # 帳票にネストする顧客情報も名前（と読みがな）・IDだけ。連絡先は出さない。
      client: { id: document.client.id, name: document.client.name, name_kana: document.client.name_kana },
      issue_date: document.issue_date, due_date: document.due_date,
      subtotal: document.subtotal, tax_amount: document.tax_amount, total: document.total,
      urls: { show: document_url(document), print: print_document_url(document),
              pdf: api_v1_document_url(document, format: :pdf) }
    }
    if detail
      payload[:notes] = document.notes
      payload[:lines] = document.document_lines.map do |line|
        {
          id: line.id, item_id: line.item_id, name: line.name, quantity: line.quantity,
          unit: line.unit, unit_price: line.unit_price, tax_rate: line.tax_rate,
          amount: line.amount, text_only: line.text_only?
        }
      end
      payload[:sources] = document.document_sources.map do |source|
        {
          id: source.id, filename: source.filename,
          content_type: source.file.content_type, byte_size: source.file.byte_size,
          url: api_v1_document_source_url(document, source), created_at: source.created_at
        }
      end
    end
    payload
  end
end
