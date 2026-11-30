import { Controller } from "@hotwired/stimulus"

// 帳票フォームの明細行の追加・削除と、品目マスタ選択時の明細への反映を行う
export default class extends Controller {
  static targets = ["container", "template"]
  static values = { items: Array }

  connect() {
    this.restripe()
    this.syncTextOnly()
  }

  // --- 明細行のドラッグ並び替え（保存時にフォームの並び順で position が付け直される） ---
  armDrag(event) {
    const row = event.target.closest("[data-line-row]")
    if (row) row.draggable = true
  }

  disarmDrag(event) {
    if (this.draggingRow) return
    const row = event.target.closest("[data-line-row]")
    if (row) row.draggable = false
  }

  dragStart(event) {
    const row = event.target.closest("[data-line-row]")
    if (!row || !row.draggable) return
    this.draggingRow = row
    event.dataTransfer.effectAllowed = "move"
    try { event.dataTransfer.setData("text/plain", "") } catch (e) { /* 一部ブラウザ向け */ }
  }

  dragOver(event) {
    if (!this.draggingRow) return
    event.preventDefault()
    const row = event.target.closest("[data-line-row]")
    if (!row || row === this.draggingRow || row.style.display === "none") return
    const rect = row.getBoundingClientRect()
    if (event.clientY - rect.top > rect.height / 2) row.after(this.draggingRow)
    else row.before(this.draggingRow)
  }

  dragEnd(event) {
    const row = event.target.closest("[data-line-row]")
    if (row) row.draggable = false
    this.draggingRow = null
    this.restripe()
  }

  // --- 文字だけの行（数量・単価などの入力欄を隠して無効化する） ---
  toggleTextOnly(event) {
    const row = event.target.closest("[data-line-row]")
    if (row) this.applyTextOnly(row, event.target.checked)
  }

  syncTextOnly() {
    this.element.querySelectorAll("[data-line-row]").forEach((row) => {
      const checkbox = row.querySelector("input[type='checkbox'][name$='[text_only]']")
      if (checkbox) this.applyTextOnly(row, checkbox.checked)
    })
  }

  applyTextOnly(row, on) {
    row.querySelectorAll(".line-num").forEach((el) => {
      el.style.display = on ? "none" : ""
      el.querySelectorAll("input, select").forEach((input) => { input.disabled = on })
    })
  }

  // 表示中の明細行を交互に色分けする（削除で隠れた行は数えない）
  restripe() {
    let alt = false
    this.containerTarget.querySelectorAll("[data-line-row]").forEach((row) => {
      if (row.style.display === "none") return
      row.classList.toggle("line-row-alt", alt)
      alt = !alt
    })
  }

  add(event) {
    event.preventDefault()
    const content = this.templateTarget.innerHTML.replaceAll("NEW_RECORD", Date.now().toString())
    this.containerTarget.insertAdjacentHTML("beforeend", content)
    this.restripe()
  }

  remove(event) {
    event.preventDefault()
    const row = event.target.closest("[data-line-row]")
    const idField = row.querySelector("input[name$='[id]']")
    const destroyField = row.querySelector("input[name$='[_destroy]']")

    if (idField && idField.value) {
      // 保存済みの行は _destroy を立てて隠す（送信時に削除される）
      destroyField.value = "1"
      row.style.display = "none"
    } else {
      row.remove()
    }
    this.restripe()
  }

  itemChanged(event) {
    const item = this.itemsValue.find((entry) => entry.id === Number(event.target.value))
    if (!item) return

    const row = event.target.closest("[data-line-row]")
    row.querySelector("input[name$='[name]']").value = item.name
    row.querySelector("input[name$='[unit_price]']").value = item.unit_price
    const costField = row.querySelector("input[name$='[cost_unit_price]']")
    if (costField) costField.value = item.cost_price ?? ""
    const unitSelect = row.querySelector("select[name$='[unit]']")
    if (unitSelect) {
      // 品目の単位がセレクトに無ければ足してから選ぶ（単位マスタに無い単位でも反映する）
      if (item.unit && ![...unitSelect.options].some((option) => option.value === item.unit)) {
        unitSelect.add(new Option(item.unit, item.unit))
      }
      unitSelect.value = item.unit || ""
    }
    row.querySelector("select[name$='[tax_rate]']").value = item.tax_rate
  }
}
