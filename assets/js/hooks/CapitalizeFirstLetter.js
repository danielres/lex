export function capitalizeFirstLetter(input) {
  const value = input.value;
  const nextValue = value.charAt(0).toUpperCase() + value.slice(1);
  if (nextValue === value) return;

  const start = input.selectionStart;
  const end = input.selectionEnd;

  input.value = nextValue;
  input.setSelectionRange(start, end);
}

export const CapitalizeFirstLetter = {
  mounted() {
    this.el.addEventListener("input", () => capitalizeFirstLetter(this.el));
  },
};
