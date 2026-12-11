export const Items = {
  mounted() {
    this.storageKey = `lex:items:${this.el.dataset.spaceId}`
    this.handleEvent("items:store", ({ collection, id, entry }) => {
      try {
        const snapshot = this.readStorage()
        const records = snapshot[collection]
        const index = records.findIndex(record => record?.id === id)
        if (!entry) {
          snapshot[collection] = records.filter(record => record?.id !== id)
        } else if (index === -1) {
          records.unshift(entry)
        } else {
          records[index] = entry
        }
        localStorage.setItem(this.storageKey, JSON.stringify(snapshot))
      } catch {
        this.pushEvent("items:storage-error", {})
      }
    })

    this.onPaste = event => this.fillOnPaste(event)
    this.el.addEventListener("paste", this.onPaste)
    this.restore()
  },

  reconnected() {
    this.restore()
  },

  destroyed() {
    this.el.removeEventListener("paste", this.onPaste)
  },

  readStorage() {
    const snapshot = JSON.parse(localStorage.getItem(this.storageKey))
    return {
      items: Array.isArray(snapshot?.items) ? snapshot.items : [],
      types: Array.isArray(snapshot?.types) ? snapshot.types : [],
    }
  },

  restore() {
    let snapshot = {}
    try {
      snapshot = this.readStorage()
    } catch {
      this.pushEvent("items:storage-error", {})
    }
    this.pushEvent("items:restore", snapshot)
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
