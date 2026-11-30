import { Controller } from "@hotwired/stimulus"

// 品目分類ツリーのドラッグ並び替え。同じ階層（同じ親）の中でだけ移動でき、
// ドロップした時点でサーバへ新しい順番を送って position を付け直す。
export default class extends Controller {
  armDrag(event) {
    const node = event.target.closest("[data-category-node]")
    if (node) node.draggable = true
  }

  disarmDrag(event) {
    if (this.draggingNode) return
    const node = event.target.closest("[data-category-node]")
    if (node) node.draggable = false
  }

  dragStart(event) {
    const node = event.target.closest("[data-category-node]")
    if (!node || !node.draggable) return
    this.draggingNode = node
    this.draggingContainer = node.parentElement
    event.dataTransfer.effectAllowed = "move"
    try { event.dataTransfer.setData("text/plain", "") } catch (e) { /* 一部ブラウザ向け */ }
  }

  dragOver(event) {
    if (!this.draggingNode) return
    const node = event.target.closest("[data-category-node]")
    if (!node || node === this.draggingNode) return
    if (node.parentElement !== this.draggingContainer) return
    event.preventDefault()
    const rect = node.getBoundingClientRect()
    if (event.clientY - rect.top > rect.height / 2) node.after(this.draggingNode)
    else node.before(this.draggingNode)
  }

  async dragEnd(event) {
    const node = this.draggingNode
    const container = this.draggingContainer
    this.draggingNode = null
    this.draggingContainer = null
    if (node) node.draggable = false
    if (!container) return

    const ids = [...container.querySelectorAll(":scope > [data-category-node]")].map((el) => Number(el.dataset.categoryNode))
    const parentParam = container.dataset.categoryChildren
    const token = document.querySelector("meta[name='csrf-token']")?.content
    const response = await fetch("/item_categories/reorder", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-CSRF-Token": token },
      body: JSON.stringify({ parent_id: parentParam === "" ? null : Number(parentParam), ids })
    })
    if (!response.ok) window.location.reload()
  }
}
