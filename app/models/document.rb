class Document < ApplicationRecord
  include ActiveSupport::NumberHelper
  KINDS = %w[ estimate order delivery invoice receipt ].freeze
  KIND_LABELS = {
    "estimate" => "見積書",
    "order" => "発注書",
    "delivery" => "納品書",
    "invoice" => "請求書",
    "receipt" => "領収書"
  }.freeze
  STATUS_LABELS = { "draft" => "下書き", "issued" => "発行済み" }.freeze
  PAYMENT_STATUS_LABELS = { "unpaid" => "未入金", "partial" => "一部入金", "paid" => "入金済み" }.freeze
  ORDER_TYPE_LABELS = { "received" => "受注（お客さんからの発注）", "placed" => "発注（業者への発注）" }.freeze
  ORDER_TYPE_SHORT_LABELS = { "received" => "受注", "placed" => "発注" }.freeze
  # 変換できる組み合わせ（変換元の種別 => 変換先の種別）
  CONVERSIONS = {
    "estimate" => %w[ order delivery invoice ],
    "order" => %w[ delivery invoice ],
    "delivery" => %w[ invoice ],
    "invoice" => %w[ receipt ],
    "receipt" => %w[]
  }.freeze

  # 注: 発注書のキーは order だと Active Record の order メソッドと衝突するため
  # purchase_order にし、DBの値だけ "order" にしている。
  enum :kind, { estimate: "estimate", purchase_order: "order", delivery: "delivery", invoice: "invoice", receipt: "receipt" }, validate: true
  enum :status, { draft: "draft", issued: "issued" }, validate: true
  # 発注書の区分: received = お客さんからの発注（受注）、placed = 業者への発注。
  # 発注書以外は NULL（enum の validate は使わず allow_nil 付きで自前検証する）
  enum :order_type, { received: "received", placed: "placed" }, prefix: :order_type
  # 入金ステータスは請求書だけが持つ（他の種別は NULL のため、
  # enum の validate は使わず allow_nil 付きで自前検証する）
  enum :payment_status, { unpaid: "unpaid", partial: "partial", paid: "paid" }, prefix: :payment

  belongs_to :tenant
  belongs_to :client
  # 作成者（手動作成のときだけ記録。定期請求などの自動作成は nil）
  belongs_to :created_by, class_name: "User", optional: true
  belongs_to :converted_from, class_name: "Document", optional: true
  has_many :conversions, class_name: "Document", foreign_key: :converted_from_id,
           dependent: :nullify, inverse_of: :converted_from
  has_many :document_lines, -> { order(:position, :id) },
           dependent: :destroy, inverse_of: :document
  has_many :document_deliveries, -> { order(sent_at: :desc, id: :desc) },
           dependent: :destroy, inverse_of: :document
  has_many :scheduled_deliveries, -> { order(scheduled_at: :asc, id: :asc) },
           class_name: "ScheduledDelivery", dependent: :destroy, inverse_of: :document
  has_many :payments, -> { order(paid_on: :asc, id: :asc) },
           dependent: :destroy, inverse_of: :document
  # 現場写真（見積書＝現場。建築版のオプション機能）
  has_many :site_photo_folders, -> { order(:position, :id) },
           dependent: :destroy, inverse_of: :document
  has_many :site_photos, -> { order(:position, :id) },
           dependent: :destroy, inverse_of: :document
  # 現場動画（見積書＝現場。現場写真オプションの内側）
  has_many :site_videos, -> { order(:id) },
           dependent: :destroy, inverse_of: :document
  has_many :photo_reports, -> { order(created_at: :desc, id: :desc) },
           dependent: :destroy, inverse_of: :document
  has_many :document_sources, -> { order(:id) },
           dependent: :destroy, inverse_of: :document
  # 発注管理の実績（明細行経由）
  has_many :actual_orders, through: :document_lines

  # 変換チェーンの下流にある帳票すべて（見積→発注・納品→請求…）。
  # 現場（＝見積書）にぶら下がる帳票をまとめて辿るために使う。
  def descendants
    result = []
    queue = conversions.to_a
    until queue.empty?
      doc = queue.shift
      next if result.any? { |d| d.id == doc.id }

      result << doc
      queue.concat(doc.conversions.to_a)
    end
    result
  end

  # 現場の請求額 = この見積から変換された発行済み請求書の合計。
  def issued_invoice_total
    descendants.select { |d| d.kind == "invoice" && d.status == "issued" }.sum(&:total)
  end

  # 発注実績の合計（未入力の行は0として数える）。
  def actual_order_total
    actual_orders.sum { |o| o.amount || 0 }
  end

  # 発注金額が未入力の明細行の数（文字だけの行は除く）。
  def actual_order_unfilled_count
    filled_line_ids = actual_orders.where.not(amount: nil).pluck(:document_line_id)
    document_lines.reject(&:text_only?).count { |line| !filled_line_ids.include?(line.id) }
  end
  # この帳票をテンプレートにする定期請求。使われている間は削除できない
  has_many :recurring_schedules, class_name: "RecurringDocument", foreign_key: :template_document_id,
           dependent: :restrict_with_error, inverse_of: :template_document

  accepts_nested_attributes_for :document_lines, allow_destroy: true,
    reject_if: ->(attrs) { attrs["name"].blank? && attrs["quantity"].blank? && attrs["unit_price"].blank? }

  validates :payment_status, inclusion: { in: PAYMENT_STATUS_LABELS.keys }, allow_nil: true
  validates :order_type, inclusion: { in: ORDER_TYPE_LABELS.keys }, allow_nil: true
  validates :issue_date, presence: true
  validates :number, presence: true, uniqueness: { scope: %i[ tenant_id kind ] }
  validate :must_have_lines
  validate :client_must_belong_to_tenant
  validate :converted_from_must_belong_to_tenant
  validate :invoice_monthly_limit_not_exceeded, on: :create

  before_validation :set_default_issue_date
  before_validation :set_default_payment_status
  # 帳票番号は作成時に採番する（発行時ではない）。一度振った番号は、
  # 発行日や種別を後から変えても振り直さない。
  before_validation :assign_number, on: :create
  before_validation :set_created_by, on: :create
  before_save :assign_line_positions

  # enum のラベル（purchase_order）→ DB値（order）。表示マップや URL は DB値で統一する
  def kind_value
    Document.kinds[kind]
  end

  def kind_label
    KIND_LABELS[kind_value]
  end

  def status_label
    STATUS_LABELS[status]
  end

  def payment_status_label
    PAYMENT_STATUS_LABELS[payment_status]
  end

  # 入金済み金額（入金レコードの合計）
  def received_amount
    payments.sum(&:amount)
  end

  # 未入金残高（過入金の場合はマイナスになる）
  def balance
    total - received_amount
  end

  # 支払期限を過ぎても未入金・一部入金の請求書かどうか
  def overdue?(today = Date.current)
    invoice? && issued? && due_date.present? && due_date < today &&
      (payment_unpaid? || payment_partial?)
  end

  # 発行済みで未入金・一部入金の請求書（未入金一覧用）。支払期限の早い順
  scope :unpaid_invoices, -> {
    invoice.issued.where(payment_status: %w[ unpaid partial ]).order(due_date: :asc, id: :asc)
  }

  # 入金合計から入金ステータスを再計算して保存する。入金の登録・変更・
  # 削除時と、合計金額が変わったときに呼ぶ。請求書以外では何もしない。
  def recalculate_payment_status!
    return self unless invoice?

    received = payments.sum(:amount)
    new_status =
      if received <= 0
        "unpaid"
      elsif received < total
        "partial"
      else
        "paid"
      end
    update!(payment_status: new_status) if payment_status != new_status
    self
  end

  def convertible_kinds
    # 業者への発注書は販売の流れに乗らないので、納品書・請求書へは変換しない
    return [] if placed_order?

    CONVERSIONS.fetch(kind_value)
  end

  def order_type_label
    ORDER_TYPE_LABELS[order_type]
  end

  # お客さんからの発注書（宛先は自社、発行はお客さん）
  def received_order?
    purchase_order? && order_type == "received"
  end

  # 業者への発注書（自社が発行）
  def placed_order?
    purchase_order? && order_type == "placed"
  end

  # 明細から合計を再計算して保存する。明細の保存後に呼ぶこと
  # （コントローラの create / update / convert から呼ぶ）。
  # --- 粗利管理（社内用。原価は帳票に印刷しない） ---
  # 原価合計 = 各明細の（数量 × 原価単価）
  def cost_total
    document_lines.sum(&:cost_amount)
  end

  # 粗利を計算する売上側の基準額。単価の入力基準に合わせる
  # （税抜表示なら小計（税抜）、税込表示なら合計（税込））
  def sales_basis
    tenant.inclusive? ? total : subtotal
  end

  def gross_profit
    sales_basis - cost_total
  end

  # 粗利率（%）。売上が0のときは nil
  def gross_margin_rate
    return nil if sales_basis.zero?

    gross_profit * 100.0 / sales_basis
  end

  def recalculate_totals!
    result = DocumentTaxCalculator.new(tenant: tenant, lines: document_lines.to_a).call
    update!(subtotal: result.subtotal, tax_amount: result.tax_amount,
            total: result.total, tax_breakdown: result.breakdown)
    recalculate_payment_status!
    self
  end

  # 変換チェーンをたどって現場（元の見積書）に解決する。
  # 見積書自身なら自分を返す。見積書にたどり着かなければ nil。
  def root_estimate
    current = self
    seen = {}
    while current
      return current if current.estimate?
      break if seen[current.id]

      seen[current.id] = true
      current = current.converted_from
    end
    nil
  end

  # 公開リンク（リンク共有）用。署名付きIDで、ログインなしに印刷画面を
  # 見られる。目的（purpose）を分け、有効期限を過ぎたものは無効になる。
  PUBLIC_LINK_PURPOSE = "public_view"
  PUBLIC_LINK_TTL = 30.days

  def public_link_token
    signed_id(purpose: PUBLIC_LINK_PURPOSE, expires_in: PUBLIC_LINK_TTL)
  end

  # 署名が不正・期限切れの場合は nil を返す
  def self.find_by_public_link_token(token)
    find_signed(token, purpose: PUBLIC_LINK_PURPOSE)
  end

  # メールで送信する。下書きなら発行済みにし、送信履歴を残す。
  def deliver_by_email!(recipient_email, send_template: nil)
    raise ArgumentError, "送信先メールアドレスがありません" if recipient_email.blank?

    delivery = attempt_delivery!(channel: "email", recipient: recipient_email, send_template: send_template)
    raise ArgumentError, delivery.error_message if delivery.failed?

    delivery
  end

  # 送信を試み、成否を送信履歴（DocumentDelivery）に記録して返す。
  # 送信できなかった場合も例外ではなく「送信不可」の履歴として残るので、
  # 後から確認して手動で再送できる。
  def attempt_delivery!(channel:, recipient:, send_template: nil)
    delivery = document_deliveries.build(tenant: tenant, channel: channel, recipient: recipient)
    begin
      raise ArgumentError, "送信先がありません" if recipient.blank?

      case channel
      when "email"
        token = public_link_token
        if tenant.html_mail_linked?
          # 連動時は帳票メールの送信をHTMLメールに任せる。
          # 即時送信・予約配信・定期作成はすべてここを通るので、予約はこのシステム側で管理できる。
          deliver_via_html_mail!(recipient: recipient, token: token, send_template: send_template)
        else
          DocumentMailer.document_email(document: self, recipient_email: recipient, token: token, send_template: send_template).deliver_now
        end
        delivery.assign_attributes(status: "sent", sent_at: Time.current,
                                   recipient_email: recipient,
                                   token_digest: Digest::SHA256.hexdigest(token))
      when "fax"
        FaxSender.deliver!(document: self, fax_number: recipient)
        delivery.assign_attributes(status: "sent", sent_at: Time.current)
      else
        raise ArgumentError, "送信方法が不正です"
      end
    rescue => e
      delivery.assign_attributes(status: "failed", error_message: e.message)
    end
    delivery.save!
    update!(status: :issued) if delivery.sent? && draft?
    delivery
  end

  # 送信不可の履歴を残す（宛先未登録など、試みる前から送れない場合）
  def record_failed_delivery!(channel:, error_message:)
    document_deliveries.create!(tenant: tenant, channel: channel, recipient: "（未登録）",
                                status: "failed", error_message: error_message)
  end

  # 別の種別へ変換した新しい帳票を作る。変換元は変更しない。
  # 取引先・件名・備考・明細を引き継ぎ、発行日は変換日、番号は新規採番になる。
  def convert_to(target_kind)
    target_kind = target_kind.to_s
    unless convertible_kinds.include?(target_kind)
      raise ArgumentError, "#{kind_label}から#{KIND_LABELS[target_kind] || target_kind}へは変換できません"
    end

    converted = tenant.documents.build(
      kind: target_kind,
      client: client,
      title: title,
      notes: notes,
      issue_date: Date.current,
      status: :draft,
      # 見積などから作る発注書は、お客さんからの発注（受注）
      order_type: (target_kind == "order" ? "received" : nil),
      converted_from: self
    )
    document_lines.each do |line|
      converted.document_lines.build(
        item: line.item, name: line.name, quantity: line.quantity, unit: line.unit,
        unit_price: line.unit_price, cost_unit_price: line.cost_unit_price, tax_rate: line.tax_rate, position: line.position, text_only: line.text_only?
      )
    end
    converted.save!
    converted.recalculate_totals!
    converted
  end

  # 同じ種別のまま複写した新しい帳票（下書き）を作る。元は変更しない。
  # 取引先・件名・備考・明細を引き継ぎ、発行日は今日、番号は新規採番。
  # 支払期限は「発行日からの日数」を引き継ぐ。入金・送信履歴は引き継がない。
  def duplicate!
    new_due_date = (Date.current + (due_date - issue_date)) if due_date && issue_date
    copy = tenant.documents.build(
      kind: kind,
      client: client,
      title: title,
      notes: notes,
      issue_date: Date.current,
      due_date: new_due_date,
      status: :draft,
      order_type: order_type
    )
    document_lines.each do |line|
      copy.document_lines.build(
        item: line.item, name: line.name, quantity: line.quantity, unit: line.unit,
        unit_price: line.unit_price, cost_unit_price: line.cost_unit_price, tax_rate: line.tax_rate, position: line.position, text_only: line.text_only?
      )
    end
    copy.save!
    copy.recalculate_totals!
    copy
  end

  private
    # HTMLメール連動時の帳票メール送信。件名・本文は通常の帳票メール
    # （DocumentMailer）と同内容を組み立て、送信だけを連動先に任せる。
    # 帳票の正規PDFも添付する（送付先の画面で印刷表示が崩れてもPDFで確認できる）。
    def deliver_via_html_mail!(recipient:, token:, send_template:)
      pdf = DocumentPdf.new(self).render
      result = HtmlMailLinkClient.new(tenant).deliver(
        to: recipient,
        subject: linked_mail_subject(send_template),
        body: linked_mail_body(token, send_template),
        attachments: [ { filename: pdf_filename,
                         content: Base64.strict_encode64(pdf),
                         content_type: "application/pdf" } ]
      )
      raise(result.error.presence || "HTMLメールへの送信依頼に失敗しました") unless result.ok?
    end

    def pdf_filename
      "#{kind_label}_#{number}.pdf"
    end

    def linked_mail_subject(send_template)
      if send_template.present?
        rendered = send_template.render_subject(self)
        return rendered if rendered.present?
      end
      "#{kind_label}（#{number}）をお送りします"
    end

    def linked_mail_body(token, send_template)
      url = Rails.application.routes.url_helpers.public_document_url(
        token, **Rails.configuration.action_mailer.default_url_options.to_h
      )
      link_block = <<~TEXT.chomp
        帳票の内容は、以下のリンクからご確認いただけます。
        （リンクの有効期限は発行から30日間です）
        帳票のPDFを添付しています。

        #{url}
      TEXT

      custom_body = send_template.render_body(self) if send_template.present?
      return "#{custom_body}\n\n#{link_block}" if custom_body.present?

      lines = [
        "#{client.name} 様",
        "",
        "いつもお世話になっております。#{tenant.name} です。",
        "#{kind_label}をお送りいたします。",
        "",
        "帳票番号：#{number}",
        "発行日：#{issue_date.strftime('%Y年%m月%d日')}"
      ]
      lines << "件名：#{title}" if title.present?
      lines << "合計金額：#{number_to_delimited(total)}円（税込）"
      lines << "お支払期限：#{due_date.strftime('%Y年%m月%d日')}" if invoice? && due_date
      lines += [ "", link_block, "", "ご不明な点がございましたら、お気軽にお問い合わせください。", "", "――", tenant.name ]
      lines << "〒#{tenant.postal_code}" if tenant.postal_code.present?
      lines << tenant.address if tenant.address.present?
      lines << "TEL: #{tenant.phone}" if tenant.phone.present?
      lines.join("\n")
    end

    def set_default_issue_date
      self.issue_date ||= Date.current
    end

    def set_created_by
      self.created_by ||= Current.user
    end

    def set_default_payment_status
      self.payment_status ||= "unpaid" if invoice?
    end

    def assign_number
      return if number.present?
      return if tenant.blank? || kind.blank? || issue_date.blank?

      sequence = DocumentSequence.next_value(tenant: tenant, kind: kind, issue_date: issue_date)
      self.number = "#{tenant.document_number_prefix}#{issue_date.strftime('%Y%m')}-#{format('%03d', sequence)}"
    end

    def assign_line_positions
      document_lines.each_with_index { |line, index| line.position = index }
    end

    # 請求書はテナントの月間上限（発行日の属する月）までしか作れない。
    # 上限が NULL のテナントは無制限。
    def invoice_monthly_limit_not_exceeded
      return unless invoice?
      return if tenant.blank? || issue_date.blank?
      return unless tenant.invoice_limit_reached?(issue_date)

      errors.add(:base, "今月の請求書の発行上限（#{tenant.monthly_invoice_limit}通）に達しました。これ以上は作成できません。")
    end

    def must_have_lines
      return if document_lines.reject(&:marked_for_destruction?).any?

      errors.add(:document_lines, "を1行以上入力してください")
    end

    def client_must_belong_to_tenant
      return if client.blank? || tenant.blank?
      return if client.tenant_id == tenant_id

      errors.add(:client, "は自社の取引先ではありません")
    end

    def converted_from_must_belong_to_tenant
      return if converted_from.blank? || tenant.blank?
      return if converted_from.tenant_id == tenant_id

      errors.add(:converted_from, "は自社の帳票ではありません")
    end
end
