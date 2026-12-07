import { Controller } from "@hotwired/stimulus"

// 決算月セレクトの横に「現在の期」を出す。決算月を変えると、
// 決算月＋1が期首月になる年度（期首の年で呼ぶ）をその場で出し直す。
export default class extends Controller {
  static targets = [ "select", "preview" ]

  update() {
    const endMonth = Number(this.selectTarget.value)
    const startMonth = endMonth % 12 + 1
    const today = new Date()
    const thisMonth = today.getMonth() + 1
    const startYear = thisMonth > endMonth ? today.getFullYear() : today.getFullYear() - 1
    const endYear = startMonth === 1 ? startYear : startYear + 1
    this.previewTarget.textContent =
      `現在の期：${startYear}年度（${startYear}年${startMonth}月〜${endYear}年${endMonth}月）`
  }
}
