# 読み込み (source materials) over the API. The rule from the AI manual:
# whatever an AI reads — e.g. a photo of handwritten notes shown in a chat —
# is saved here FIRST, so the material stays in the system and the draft
# built from it remains traceable.
class Api::V1::DocumentSourcesController < Api::BaseController
  def index
    return unless require_scope(:read)

    document = find_document
    render json: { sources: document.document_sources.map { |s| source_payload(document, s) } }
  end

  def create
    return unless require_scope(:write)

    document = find_document
    source = document.document_sources.build(tenant: current_tenant)
    source.file.attach(params.expect(:file))
    source.save!
    render json: { source: source_payload(document, source) }, status: :created
  end

  # Sends the AI to the actual file (signed Active Storage URL).
  def show
    return unless require_scope(:read)

    document = find_document
    source = document.document_sources.find(params.expect(:id))
    redirect_to rails_blob_url(source.file, disposition: "inline"), allow_other_host: true
  end

  private

  def find_document
    current_tenant.documents.find(params.expect(:document_id))
  end

  def source_payload(document, source)
    {
      id: source.id, document_id: document.id, filename: source.filename,
      content_type: source.file.content_type, byte_size: source.file.byte_size,
      url: api_v1_document_source_url(document, source), created_at: source.created_at
    }
  end
end
