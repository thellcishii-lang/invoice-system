import { Controller } from "@hotwired/stimulus"

// 帳票フォームの明細行の追加・削除と、品目マスタ選択時の明細への反映を行う
export default class extends Controller {
  static targets = ["container", "template", "textTemplate"]
  static values = { items: Array, categories: Array }

  connect() {
    this.restripe()
    this.syncTextOnly()
    document.addEventListener("click", this.closeItemResults)
  }

  disconnect() {
    document.removeEventListener("click", this.closeItemResults)
  }

  closeItemResults = (event) => {
    if (event.target.closest(".item-search") || event.target.closest(".item-results")) return
    if (event.target.closest(".category-picker") || event.target.closest("[data-action*='openCategoryPicker']")) return
    this.element.querySelectorAll(".item-results").forEach((box) => box.classList.add("hidden"))
    this.closePickers()
  }

  closePickers() {
    this.element.querySelectorAll(".category-picker").forEach((box) => box.classList.add("hidden"))
  }

  // --- 品目マスタの分類ピッカー（大分類→中分類→小分類→品目と掘り下げて選ぶ） ---
  openCategoryPicker(event) {
    event.preventDefault()
    const row = event.target.closest("[data-line-row]")
    if (!row) return
    row.querySelector(".item-results").classList.add("hidden")
    this.renderPicker(row, [])
  }

  pickerPath(row) {
    try { return JSON.parse(row.dataset.pickerPath || "[]") } catch (e) { return [] }
  }

  findCategory(id, nodes) {
    for (const node of nodes) {
      if (node.id === id) return node
      const found = this.findCategory(id, node.children || [])
      if (found) return found
    }
    return null
  }

  pickerNodes(path) {
    let nodes = this.categoriesValue
    let current = null
    for (const id of path) {
      current = this.findCategory(id, nodes)
      if (!current) return { nodes: [], current: null }
      nodes = current.children || []
    }
    return { nodes, current }
  }

  renderPicker(row, path) {
    const box = row.querySelector(".category-picker")
    if (!box) return
    row.dataset.pickerPath = JSON.stringify(path)
    const { nodes, current } = this.pickerNodes(path)

    let html = '<div class="flex flex-wrap gap-1 px-3 py-2 text-sm border-b border-gray-200 bg-gray-50 sticky top-0">'
    html += `<button type="button" class="text-blue-600 hover:underline" data-picker-path="0">分類</button>`
    path.forEach((id, index) => {
      const node = this.findCategory(id, this.categoriesValue)
      if (!node) return
      html += `<span class="text-gray-400">›</span><button type="button" class="text-blue-600 hover:underline" data-picker-path="${index + 1}">${this.escapeHtml(node.name)}</button>`
    })
    html += "</div>"

    if (nodes.length > 0) {
      html += nodes.map((node) =>
        `<button type="button" class="flex w-full items-center justify-between px-3 py-2 text-sm text-left hover:bg-blue-50" data-category-id="${node.id}">` +
        `<span><span class="font-medium">${this.escapeHtml(node.name)}</span>` +
        `<span class="block text-gray-400 text-xs">${this.escapeHtml(node.code || "")}</span></span>` +
        `<span class="text-gray-400">›</span></button>`
      ).join("")
    } else if (current) {
      const items = this.itemsValue.filter((item) => item.category_id === current.id)
      if (items.length === 0) {
        html += '<div class="px-3 py-2 text-sm text-gray-400">この分類に品目はありません</div>'
      } else {
        html += items.map((item) =>
          `<button type="button" class="block w-full text-left px-3 py-2 text-sm hover:bg-blue-50" data-item-pick="${item.id}">` +
          `<span class="font-medium">${this.escapeHtml(item.name)}</span>` +
          `<span class="block text-gray-400 text-xs">${this.escapeHtml(item.code || "")} ・ ${Number(item.unit_price).toLocaleString()}円</span></button>`
        ).join("")
      }
    } else {
      html += '<div class="px-3 py-2 text-sm text-gray-400">分類がありません</div>'
    }

    box.innerHTML = html
    box.classList.remove("hidden")
  }

  pickerClick(event) {
    const button = event.target.closest("[data-category-id], [data-item-pick], [data-picker-path]")
    if (!button) return
    const row = event.target.closest("[data-line-row]")
    if (!row) return
    if (button.hasAttribute("data-item-pick")) {
      this.pickItem(row, Number(button.dataset.itemPick))
      this.closePickers()
      return
    }
    let path = this.pickerPath(row)
    if (button.hasAttribute("data-category-id")) {
      path = [...path, Number(button.dataset.categoryId)]
    } else if (button.hasAttribute("data-picker-path")) {
      path = path.slice(0, Number(button.dataset.pickerPath))
    }
    this.renderPicker(row, path)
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
  // text_only は hidden フィールドで持つ（「＋ テキスト行」で追加する行は true）。
  syncTextOnly() {
    this.element.querySelectorAll("[data-line-row]").forEach((row) => {
      const field = row.querySelector("input[type='hidden'][name$='[text_only]']")
      if (field) this.applyTextOnly(row, field.value === "true")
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
    this.syncTextOnly()
    this.restripe()
  }

  addText(event) {
    event.preventDefault()
    const content = this.textTemplateTarget.innerHTML.replaceAll("NEW_RECORD", Date.now().toString())
    this.containerTarget.insertAdjacentHTML("beforeend", content)
    this.syncTextOnly()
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

  // 品目マスタは打ちながら絞る（数が多くても選べるように）
  itemSearchInput(event) {
    const input = event.target
    const row = input.closest("[data-line-row]")
    const box = row.querySelector(".item-results")
    const picker = row.querySelector(".category-picker")
    if (picker) picker.classList.add("hidden")
    if (!box) return
    // 選び直すために文字を変えたら、前の選択は解除する（直接入力として扱う）
    const idField = row.querySelector(".item-id-field")
    if (idField && idField.value && input.dataset.pickedLabel !== input.value) idField.value = ""

    const query = input.value.trim().toLowerCase()
    if (!query) {
      box.classList.add("hidden")
      box.innerHTML = ""
      return
    }
    const matches = this.itemsValue.filter((item) =>
      item.name.toLowerCase().includes(query) || (item.code || "").toLowerCase().includes(query)
    ).slice(0, 20)
    if (!matches.length) {
      box.innerHTML = '<div class="px-3 py-2 text-sm text-gray-400">見つかりません（品名に直接入力できます）</div>'
    } else {
      box.innerHTML = matches.map((item) =>
        `<button type="button" class="block w-full text-left px-3 py-2 text-sm hover:bg-blue-50" data-item-pick="${item.id}">` +
        `<span class="font-medium">${this.escapeHtml(item.name)}</span>` +
        `<span class="block text-gray-400 text-xs">${this.escapeHtml(item.code || "")}${item.category ? " ・ " + this.escapeHtml(item.category) : ""} ・ ${Number(item.unit_price).toLocaleString()}円</span></button>`
      ).join("")
      box.querySelectorAll("[data-item-pick]").forEach((button) =>
        button.addEventListener("mousedown", (e) => {
          e.preventDefault()
          this.pickItem(row, Number(button.dataset.itemPick))
        })
      )
    }
    box.classList.remove("hidden")
  }

  pickItem(row, id) {
    const item = this.itemsValue.find((entry) => entry.id === id)
    if (!item) return

    row.querySelector(".item-id-field").value = item.id
    const search = row.querySelector(".item-search")
    search.value = `${item.code || ""} ${item.name}`.trim()
    search.dataset.pickedLabel = search.value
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
    const box = row.querySelector(".item-results")
    if (box) box.classList.add("hidden")
  }

  escapeHtml(text) {
    return String(text ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]))
  }
}
