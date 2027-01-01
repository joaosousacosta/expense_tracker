import { Controller } from "@hotwired/stimulus"

// The browser opens and closes the <details>. This changes the year without leaving the page, and closes it like a menu.
export default class extends Controller {
  static targets = [ "details", "year", "month" ]
  static values = { selected: String, year: Number }

  changeYear({ params: { by } }) {
    this.showYear(Number(this.yearTarget.textContent) + by)
  }

  // Opens on the year on screen, also in the copy Turbo shows when going back
  reset() {
    this.showYear(this.yearValue)
  }

  leave({ relatedTarget }) {
    if (relatedTarget && !this.element.contains(relatedTarget)) this.close()
  }

  clickOutside({ target }) {
    if (!this.element.contains(target)) this.close()
  }

  escape() {
    if (!this.detailsTarget.open) return

    this.close()
    this.detailsTarget.querySelector("summary").focus()
  }

  close() {
    this.detailsTarget.open = false
  }

  showYear(number) {
    const year = String(number).padStart(4, "0")
    this.yearTarget.textContent = year

    this.monthTargets.forEach((link, index) => {
      const month = `${year}-${String(index + 1).padStart(2, "0")}`
      link.search = `?month=${month}`
      if (month === this.selectedValue) link.setAttribute("aria-current", "true")
      else link.removeAttribute("aria-current")
    })
  }
}
