class CreateActualOrders < ActiveRecord::Migration[8.1]
  def change
    create_table :actual_orders do |t|
      t.references :tenant, null: false, foreign_key: true
      t.references :document_line, null: false, foreign_key: true, index: { unique: true }
      # 発注先は取引先マスター（clients）から選ぶ。未選択は null。
      t.references :vendor, foreign_key: { to_table: :clients }
      # 実際に発注した金額（行単位の合計）。未入力は null（原価0円とは区別する）。
      t.integer :amount

      t.timestamps
    end
  end
end
