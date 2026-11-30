export const VisualViewportHeight = {
  mounted() {
    const viewport = this.el.ownerDocument.defaultView?.visualViewport
    if (!viewport) return

    this.viewport = viewport
    this.syncHeight = () => {
      if (viewport.scale === 1) {
        this.el.style.setProperty('--visual-viewport-height', `${viewport.height}px`)
      } else {
        this.el.style.removeProperty('--visual-viewport-height')
      }
    }

    viewport.addEventListener('resize', this.syncHeight)
    this.syncHeight()
  },

  updated() {
    this.syncHeight?.()
  },

  destroyed() {
    this.viewport?.removeEventListener('resize', this.syncHeight)
    this.el.style.removeProperty('--visual-viewport-height')
  },
}
