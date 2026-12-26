defmodule LexWeb.Live.Item.Components do
  use LexWeb, :html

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
