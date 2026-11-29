export const ShortcutComponent = {
  mounted() {
    this.abortController = new AbortController();
    const { signal } = this.abortController;
    const shortcutKey = this.el.getAttribute("phx-hook-shortcut-key");
    const firstChild = this.el.querySelector(":first-child");

    document.addEventListener("keydown", (e) => {
      if (e.key === "Alt") {
        e.preventDefault();
        const focusedElement = document.activeElement;
        const hint = this.el.querySelector(".hint");
        if (hint) hint.classList.remove("hidden");
      }

      if (e.altKey && e.key === shortcutKey) {
        e.preventDefault();
        firstChild.focus();
        firstChild.click();
      };
    }, { signal });

    document.addEventListener("keyup", (e) => {
      const hint = this.el.querySelector(".hint");
      if (hint) hint.classList.add("hidden");
    }, { signal });
  },
  destroyed() { this.abortController.abort() }
};
