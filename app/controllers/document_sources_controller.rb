# 読み込み (source materials) from the app screens: upload the 書き出し
# (photo/file) against a document so an AI can read it via the API window.
class DocumentSourcesController < ApplicationController
  before_action :set_document

  def create
    source = @document.document_sources.build(tenant: Current.tenant)
    source.file.attach(params.dig(:document_source, :file))
    if source.save
      redirect_to @document, notice: "読み込みに保存しました。"
    else
      redirect_to @document, alert: "読み込みに保存できませんでした: #{source.errors.full_messages.join('、')}"
    end
  end

  def destroy
    source = @document.document_sources.find(params.expect(:id))
    source.destroy!
    redirect_to @document, notice: "読み込みの資料を削除しました。"
  end

  private

  def set_document
    @document = Current.tenant.documents.find(params.expect(:document_id))
  end
end
