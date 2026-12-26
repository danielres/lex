defmodule LexWeb.ItemsLive.Components do
  use LexWeb, :html

  attr :name, :string, required: true
  attr :class, :string, default: ""

  def type_name(assigns) do
    ~H"""
    <span class={["text-xs opacity-70 small-caps", @class]}>{@name}</span>
    """
  end

  attr :active?, :boolean, required: true
  attr :patch, :string, default: nil
  attr :count, :integer, required: true
  attr :rest, :global
  slot :inner_block, required: true

  def type_button(assigns) do
    classes = [
      "btn btn-sm small-caps border-none pr-1",
      if(assigns.active?,
        do: "btn-info",
        else: "bg-base-100/80 opacity-60 hover:opacity-100 transition"
      )
    ]

    assigns = assign(assigns, :classes, classes)

    ~H"""
    <.link :if={@patch} patch={@patch} class={@classes} aria-current={@active? && "true"} {@rest}>
      <.type_label count={@count}>{render_slot(@inner_block)}</.type_label>
    </.link>
    <button :if={!@patch} type="button" class={@classes} aria-pressed={to_string(@active?)} {@rest}>
      <.type_label count={@count}>{render_slot(@inner_block)}</.type_label>
    </button>
    """
  end

  attr :count, :integer, required: true
  slot :inner_block, required: true

  defp type_label(assigns) do
    ~H"""
    {render_slot(@inner_block)} <sup class="opacity-80 font-bold">{@count}</sup>
    """
  end
end
