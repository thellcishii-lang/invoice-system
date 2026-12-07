import { Controller } from "@hotwired/stimulus"

// 品目一覧の原価をその場で保存する。入力が変わったら PATCH し、成功したら
// ✓ を出して終わり。画面遷移しないので分類の絞り込みや検索条件はそのまま。
export default class extends Controller {
  static targets = [ "input", "status" ]
  static values = { url: String }

  async save() {
    const input = this.inputTarget
    const raw = input.value.trim()
    const value = raw === "" ? null : Number(raw)
    if (value !== null && (!Number.isInteger(value) || value < 0)) {
      input.classList.add("border-red-500")
      return
    }

    const token = document.querySelector("meta[name='csrf-token']")?.content
    try {
      const response = await fetch(this.urlValue, {
        method: "PATCH",
        headers: { "Content-Type": "application/json", "X-CSRF-Token": token, "Accept": "application/json" },
        body: JSON.stringify({ item: { cost_price: value } })
      })
      if (!response.ok) throw new Error("save failed")
      input.defaultValue = input.value
      input.classList.remove("border-red-500")
      this.flash("✓", "text-green-600")
    } catch (_error) {
      input.value = input.defaultValue
      input.classList.add("border-red-500")
      this.flash("保存できませんでした", "text-red-600")
    }
  }

  flash(text, colorClass) {
    const status = this.statusTarget
    status.textContent = text
    status.classList.remove("hidden", "text-green-600", "text-red-600")
    status.classList.add(colorClass)
    clearTimeout(this.hideTimer)
    this.hideTimer = setTimeout(() => status.classList.add("hidden"), 1500)
  }
}
