defmodule LexWeb.Components.Shortcut do
  @moduledoc """
  Components for the WikWeb application.
  """
  use Phoenix.Component
  use LexWeb, :live_view

  attr :key, :string, default: nil
  attr :class, :string, default: nil
  attr :direction, :string, default: "top"
  attr :id, :string, default: ""
  slot :inner_block, required: true

  def render(%{key: key} = assigns) when is_binary(key) do
    direction_class =
      case assigns.direction do
        "top" -> "tooltip-top"
        "bottom" -> "tooltip-bottom"
        "left" -> "tooltip-left"
        "right" -> "tooltip-right"
      end

    assigns = assigns |> assign(direction_class: direction_class)

    ~H"""
    <div
      class={[
        "z-50",
        "shortcut-tooltip",
        "sm:tooltip",
        "tooltip-accent",
        @direction_class,
        @class
      ]}
      id={if @id == "", do: "shortcut-#{@key}", else: @id}
      phx-hook="ShortcutComponent"
      phx-hook-shortcut-key={@key}
    >
      {render_slot(@inner_block)}

      <div class={[
        "max-sm:hidden",
        "tooltip-content px-1.5 py-0",
        "text-xs",
        "flex gap-0.5 items-baseline"
      ]}>
        <span>alt</span>
        <span>+</span>
        <span class="font-bold text-sm">{@key}</span>
      </div>
    </div>
    """
  end

  def render(assigns) do
    ~H"""
    {render_slot(@inner_block)}
    """
  end
end
