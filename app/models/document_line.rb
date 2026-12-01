class DocumentLine < ApplicationRecord
  # 税率: standard=標準税率10% / reduced=軽減税率8%（品目の税率区分とスナップショットで保持）
  enum :tax_rate, { standard: "standard", reduced: "reduced" }, validate: true

  belongs_to :document
  belongs_to :item, optional: true
  # 発注管理の実績（見積の行にだけ付く）
  has_one :actual_order, dependent: :destroy

  validates :name, presence: true
  validates :quantity, numericality: { greater_than: 0 }, unless: :text_only?
  validates :unit_price, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, unless: :text_only?

  # 文字だけの行は見出し・注記用。数量・単価・原価は持たず、金額は常に0（合計に影響しない）
  before_validation :zero_numbers_for_text_only, if: :text_only?

  before_save :calculate_amount

  # 粗利 = 金額 − 原価（原価は社内用。帳票には印刷しない）
  def gross_profit
    amount - cost_amount
  end

  private
    def zero_numbers_for_text_only
      self.quantity = 0
      self.unit_price = 0
      self.cost_unit_price = 0
    end

    # 金額 = 数量 × 単価（端数処理はテナント設定に従う。税込表示なら税込金額）
    def calculate_amount
      rounding = document.tenant.tax_rounding
      self.amount = DocumentTaxCalculator.line_amount(
        quantity: quantity, unit_price: unit_price, rounding: rounding
      )
      self.cost_amount = DocumentTaxCalculator.line_amount(
        quantity: quantity, unit_price: cost_unit_price, rounding: rounding
      )
    end
end
