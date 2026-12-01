class ActualOrder < ApplicationRecord
  # 発注管理（社内向け）: 見積の行ごとに「どこに・いくらで発注したか」の実績。
  # 業者に出す発注書（Document の purchase_order）とは別物。
  belongs_to :tenant
  belongs_to :document_line
  belongs_to :vendor, class_name: "Client", optional: true

  validates :amount, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  validate :vendor_must_belong_to_tenant

  private

  def vendor_must_belong_to_tenant
    return if vendor.blank? || tenant.blank?
    return if vendor.tenant_id == tenant_id

    errors.add(:vendor, "は自社の取引先ではありません")
  end
end
