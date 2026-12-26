export const ItemDialog = {
  mounted() {
    this.trigger = document.activeElement
    this.el.addEventListener("cancel", (event) => {
      event.preventDefault()
      this.pushEvent(this.el.dataset.cancel, {})
    })
    this.el.showModal()
  },

  destroyed() {
    this.trigger?.focus({ preventScroll: true })
  },
}
