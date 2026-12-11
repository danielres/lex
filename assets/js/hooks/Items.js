export const Items = {
  mounted() {
    this.onPaste = event => this.fillOnPaste(event)
    this.el.addEventListener("paste", this.onPaste)
  },

  destroyed() {
    this.el.removeEventListener("paste", this.onPaste)
  },

  fillOnPaste(event) {
    const source = event.target
    const form = source.form
    const key = source.dataset?.pasteField
    if (!form || !key || source.readOnly) return

    // Let the browser insert the URL and send the form change before running the automation.
    setTimeout(() => {
      if (!form.isConnected) return
      this.pushEvent("items:form:paste", {
        type_id: form.dataset.typeId,
        field: key,
        url: source.value.trim(),
      })
    }, 0)
  },
}
