export const ShortcutComponent = {
  mounted() {
    this.abortController = new AbortController();
    const { signal } = this.abortController;
    const shortcutKey = this.el.getAttribute("phx-hook-shortcut-key");
    const firstChild = this.el.querySelector(":first-child");

    document.addEventListener("keydown", (e) => {
      if (e.key === "Alt") {
        e.preventDefault();
        this.el.classList.add("tooltip-open");
      }

      if (e.altKey && e.key === shortcutKey) {
        e.preventDefault();
        firstChild.focus();
        firstChild.click();
      };
    }, { signal });

    document.addEventListener("keyup", (e) => {
      if (e.key === "Alt") e.preventDefault();
      if (!e.altKey) this.el.classList.remove("tooltip-open");
    }, { signal });

    window.addEventListener("blur", () => {
      this.el.classList.remove("tooltip-open");
    }, { signal });
  },
  destroyed() { this.abortController.abort() }
};
