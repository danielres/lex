defmodule LexWeb.Live.Item.Components do
  use LexWeb, :html

  attr :id, :string, required: true
  attr :on_close, :string, required: true
  slot :title, required: true
  slot :header
  slot :footer
  slot :inner_block, required: true

  def dialog(assigns) do
    ~H"""
    <dialog
      id={@id}
      aria-labelledby={@id <> "-title"}
      class="modal p-4"
      data-cancel={@on_close}
      phx-hook="ItemDialog"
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

  attr :name, :string, required: true
  attr :class, :string, default: ""

  def type_name(assigns) do
    ~H"""
    <span class={["text-xs opacity-70 small-caps", @class]}>{@name}</span>
    """
  end

  attr :class, :any, default: ""
  attr :on_select, :string, default: nil
  attr :options, :list, required: true

  def type_buttons(assigns) do
    assigns = assign(assigns, :options, Enum.sort_by(assigns.options, &String.downcase(&1.name)))

    ~H"""
    <ul
      id="item-type-buttons"
      aria-label="Type"
      class={[@options != [] && @class]}
      data-testid={@on_select && "item-type-selector"}
      phx-hook="AutoAnimate"
    >
      <li :for={option <- @options} id={"item-type-button-#{option.id}"}>
        <.type_button option={option} on_select={@on_select} />
      </li>
    </ul>
    """
  end

  defp type_button(assigns) do
    classes = [
      "btn btn-sm small-caps border-none pr-1",
      if(assigns.option.active?,
        do: "btn-info",
        else: "bg-base-100/80 opacity-60 hover:opacity-100 transition"
      )
    ]

    assigns = assign(assigns, :classes, classes)

    ~H"""
    <button
      :if={@on_select}
      aria-pressed={to_string(@option.active?)}
      class={@classes}
      data-testid="item-type-option"
      phx-click={@on_select}
      phx-value-id={@option.id}
      type="button"
    >
      <.type_label option={@option} />
    </button>
    <.link
      :if={!@on_select}
      aria-current={@option.active? && "true"}
      class={@classes}
      data-testid="item-filter"
      patch={@option.patch}
    >
      <.type_label option={@option} />
    </.link>
    """
  end

  defp type_label(assigns) do
    ~H"""
    {@option.name} <sup class="opacity-80 font-bold">{@option.count}</sup>
    """
  end
end
