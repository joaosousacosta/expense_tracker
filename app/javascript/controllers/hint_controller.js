import { Controller } from "@hotwired/stimulus"

// The browser opens and closes the <details>. This adds the Close button and what Turbo needs.
export default class extends Controller {
  static targets = [ "details" ]

  close() {
    this.detailsTarget.open = false
    this.detailsTarget.querySelector("summary").focus()
  }

  // Going back shows the page's cached copy, which would keep it open
  reset() {
    this.detailsTarget.open = false
  }

  // The import page refreshes in place after each change, and the server's copy is always closed
  keepOpen(event) {
    if (event.target === this.detailsTarget && event.detail.attributeName === "open") event.preventDefault()
  }
}
