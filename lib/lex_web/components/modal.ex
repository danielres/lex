defmodule LexWeb.Components.Modal do
  use LexWeb, :html

  attr :id, :string, required: true
  attr :on_close, :string, required: true
  slot :title, required: true
  slot :header
  slot :footer
  slot :inner_block, required: true

  def render(assigns) do
    ~H"""
    <dialog
      id={@id}
      aria-labelledby={@id <> "-title"}
      class="modal p-4"
      data-cancel={@on_close}
      phx-hook="Modal"
      phx-mounted={JS.ignore_attributes("open")}
    >
      <div class={[
        "modal-box flex flex-col overflow-hidden",
        "p-0",
        "w-full max-w-2xl max-h-full",
        "bg-base-200 border-2 border-base-content/20"
      ]}>
        <div class={[
          "flex shrink-0 items-center justify-between gap-3",
          "mb-3",
          "border-b border-base-content/20",
          "pl-4 pr-2 py-2"
        ]}>
          <h2 id={@id <> "-title"} class="text-lg break-words min-w-0">
            {render_slot(@title)}
          </h2>
          <button
            aria-label="Close"
            class="btn btn-circle btn-sm btn-ghost"
            phx-click={@on_close}
            type="button"
          >
            <.icon name="hero-x-mark" />
          </button>
        </div>
        <div :if={@header != []} class="shrink-0">{render_slot(@header)}</div>
        <div class="min-h-0 overflow-y-auto p-4">{render_slot(@inner_block)}</div>
        <div :if={@footer != []} class="modal-action shrink-0">{render_slot(@footer)}</div>
      </div>
    </dialog>
    """
  end
end
