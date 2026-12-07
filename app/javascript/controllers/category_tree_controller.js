import { Controller } from "@hotwired/stimulus"

// 品目分類ツリーのアコーディオン。親ノードの ▸/▾ ボタンで子分類の表示を
// 切り替えるだけ。名前リンクは従来どおり一覧の絞り込みで、ドラッグ並び替え
// （category-sort）とは無関係。子分類の div はノード div の直後の兄弟。
export default class extends Controller {
  toggle(event) {
    const button = event.currentTarget
    const node = button.closest("[data-category-node]")
    if (!node) return
    const children = node.nextElementSibling
    if (!children || !children.hasAttribute("data-category-children")) return

    const collapsed = children.classList.toggle("hidden")
    button.textContent = collapsed ? "▸" : "▾"
    button.setAttribute("aria-expanded", String(!collapsed))
  }
}
