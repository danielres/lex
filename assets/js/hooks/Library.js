const fieldName = key => `item[fields][${key}]`

export const Library = {
  mounted() {
    this.storageKey = `lex:library:${this.el.dataset.spaceId}`
    this.handleEvent("library:store", ({ collection, id, entry }) => {
      try {
        const snapshot = this.readStorage()
        const otherEntries = snapshot[collection].filter(record => record?.id !== id)
        snapshot[collection] = entry ? [entry, ...otherEntries] : otherEntries
        localStorage.setItem(this.storageKey, JSON.stringify(snapshot))
      } catch {
        this.pushEvent("library:storage-error", {})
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
      this.pushEvent("library:storage-error", {})
    }
    this.pushEvent("library:restore", snapshot)
  },

  fillOnPaste(event) {
    const source = event.target
    const form = source.form
    const key = form?.dataset.pasteField
    if (!key || source.name !== fieldName(key)) return

    const destination = form.elements.namedItem(fieldName(form.dataset.pasteDestination))
    if (!destination) return

    const request = Symbol()
    this.pasteRequest = request
    const previousValue = destination.value

    // Read the field after the browser has inserted the clipboard text.
    setTimeout(() => {
      if (!form.isConnected || this.pasteRequest !== request) return
      const value = source.value
      this.pushEvent("library:paste", {
        type_id: form.dataset.typeId,
        field: key,
        url: value.trim(),
      }, ({ timestamp }) => {
        if (!timestamp || this.pasteRequest !== request || !form.isConnected) return
        if (source.value !== value || destination.value !== previousValue) return

        destination.value = new Date(timestamp).toLocaleString()
      })
    }, 0)
  },
}
