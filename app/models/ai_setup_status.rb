# setup-status の内容。GET /setup-status の応答と、AI連携URLを開いた
# 本文の冒頭（接続確認・現状）で同じものを使う（builderと同じ形）。
# 続きパスを叩けないAIでも、連携URLを開いた時点で現状が分かる。
class AiSetupStatus
  def self.build(tenant:, api_key:)
    documents = tenant.documents
    draft_count = documents.draft.count
    recent = documents.order(updated_at: :desc).limit(5).map do |doc|
      {
        id: doc.id,
        kind: doc.kind,
        kind_label: doc.kind_label,
        title: doc.title,
        status: doc.status,
        status_label: doc.status_label
      }
    end

    remaining = []
    if tenant.clients.count.zero?
      remaining << "まだ顧客が登録されていません。顧客名を聞いて、名前だけ登録する提案をしてください（連絡先は人が画面で登録します）"
    end
    remaining << "下書きの書類が#{draft_count}件あります。内容を確認して、発行するか利用者に聞いてください" if draft_count.positive?

    {
      ok: true,
      service: "見積・請求書システム AI窓口",
      connected: true,
      tenant: { id: tenant.id, name: tenant.name },
      scopes: api_key.scopes,
      counts: {
        documents: documents.count,
        documents_draft: draft_count,
        documents_issued: documents.issued.count,
        clients: tenant.clients.count,
        items: tenant.items.count
      },
      recent_documents: recent,
      remaining: remaining,
      next: "GET /manual（連携URLの続きなら /manual、ヘッダー認証なら /api/v1/manual）で使い方を読んでから、現状を利用者に報告してください。詳しい取扱説明は https://見積・請求書システム.com/ai-manual/"
    }
  end

  # 本文の冒頭に載せる現状の行（builderの setupStatusLines 相当）。
  def self.lines(status)
    return [] unless status && status[:connected]

    counts = status[:counts]
    lines = [
      "接続できています。見積・請求書システム AI窓口につながりました。",
      "",
      "テナント: 「#{status.dig(:tenant, :name)}」",
      "書類: 全#{counts[:documents]}件（下書き#{counts[:documents_draft]}件・発行済み#{counts[:documents_issued]}件）／顧客#{counts[:clients]}件／品目#{counts[:items]}件"
    ]

    recent = status[:recent_documents] || []
    if recent.any?
      lines << ""
      lines << "最近の書類:"
      recent.each do |doc|
        lines << "- #{doc[:kind_label]}「#{doc[:title].presence || "（件名なし）"}」（#{doc[:status_label]}） id: #{doc[:id]}"
      end
    end

    remaining = status[:remaining] || []
    if remaining.any?
      lines << ""
      lines << "残っていること:"
      remaining.each { |item| lines << "- #{item}" }
    end

    lines << ""
    lines << "次の一手: #{status[:next]}" if status[:next]
    lines << ""
    lines << "---"
    lines << ""
    lines
  end
end
