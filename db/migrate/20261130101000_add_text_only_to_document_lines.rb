class AddTextOnlyToDocumentLines < ActiveRecord::Migration[8.1]
  def change
    add_column :document_lines, :text_only, :boolean, default: false, null: false
  end
end
