import { Controller } from "@hotwired/stimulus"

// グリッドのカードをポインターでドラッグして並び替える（マウス・タッチ両対応）。
// つまみ（[data-drag-handle]）を掴んだときだけドラッグが始まるので、
// カードのタップ（拡大・選択）と、画面のスクロールはそのまま使える。
// 並び替えが終わったら data-drag-sort-url-value へ { ids: [...] } をPOSTする。
export default class extends Controller {
  static values = { url: String }

  connect() {
    this.drag = null
    this.suppressClickUntil = 0
    this.element.addEventListener("click", (event) => {
      if (Date.now() < this.suppressClickUntil) {
        event.stopPropagation()
        event.preventDefault()
      }
    }, true)
    this.element.querySelectorAll("[data-drag-handle]").forEach(handle => {
      handle.style.touchAction = "none"
      handle.addEventListener("pointerdown", (event) => this.start(event, handle))
    })
  }

  items() {
    return [...this.element.querySelectorAll("[data-sort-item]")]
  }

  start(event, handle) {
    const item = handle.closest("[data-sort-item]")
    if (!item) return
    event.preventDefault()
    const rect = item.getBoundingClientRect()
    this.drag = {
      item,
      pointerId: event.pointerId,
      startX: event.clientX,
      startY: event.clientY,
      offsetX: event.clientX - rect.left,
      offsetY: event.clientY - rect.top,
      width: rect.width,
      active: false,
      changed: false
    }
    handle.setPointerCapture(event.pointerId)
    handle.addEventListener("pointermove", this.move)
    handle.addEventListener("pointerup", this.end, { once: true })
    handle.addEventListener("pointercancel", this.end, { once: true })
    this.drag.handle = handle
  }

  move = (event) => {
    const drag = this.drag
    if (!drag || event.pointerId !== drag.pointerId) return
    if (!drag.active) {
      if (Math.abs(event.clientX - drag.startX) < 5 && Math.abs(event.clientY - drag.startY) < 5) return
      drag.active = true
      drag.item.style.width = `${drag.width}px`
      drag.item.style.opacity = "0.9"
      drag.item.style.zIndex = "30"
      drag.item.style.position = "relative"
      drag.item.style.boxShadow = "0 10px 24px rgba(0,0,0,0.25)"
    }

    // まず変形を戻して素の位置を取り、ポインタの下のカードの前後に差し込む
    drag.item.style.transform = ""
    drag.item.style.pointerEvents = "none"
    const under = document.elementFromPoint(event.clientX, event.clientY)
    drag.item.style.pointerEvents = ""
    const target = under ? under.closest("[data-sort-item]") : null
    if (target && target !== drag.item && this.element.contains(target)) {
      const t = target.getBoundingClientRect()
      const itemRect = drag.item.getBoundingClientRect()
      const sameRow = Math.abs(t.top - itemRect.top) < t.height / 2
      const after = sameRow ? (event.clientX > t.left + t.width / 2) : (event.clientY > t.top + t.height / 2)
      const ref = after ? target.nextElementSibling : target
      if (ref !== drag.item && drag.item.nextElementSibling !== ref) {
        target.parentElement.insertBefore(drag.item, ref)
        drag.changed = true
      }
    }
    // 差し込み後の素の位置から、ポインタに付いてくるよう変形し直す
    const layout = drag.item.getBoundingClientRect()
    const tx = event.clientX - drag.offsetX - layout.left
    const ty = event.clientY - drag.offsetY - layout.top
    drag.item.style.transform = `translate(${tx}px, ${ty}px)`
  }

  end = () => {
    const drag = this.drag
    if (!drag) return
    drag.handle.removeEventListener("pointermove", this.move)
    const { item } = drag
    item.style.transform = ""
    item.style.opacity = ""
    item.style.zIndex = ""
    item.style.position = ""
    item.style.boxShadow = ""
    item.style.width = ""
    const changed = drag.active && drag.changed
    this.drag = null
    if (drag.active) this.suppressClickUntil = Date.now() + 300
    if (changed) this.save()
  }

  async save() {
    const ids = this.items().map(item => item.dataset.id)
    const token = document.querySelector("meta[name='csrf-token']")?.content
    try {
      const response = await fetch(this.urlValue, {
        method: "POST",
        headers: { "Content-Type": "application/json", "X-CSRF-Token": token },
        body: JSON.stringify({ ids })
      })
      if (!response.ok) window.location.reload()
    } catch (_error) {
      window.location.reload()
    }
  }
}
