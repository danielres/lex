defmodule LexWeb.Components.Shortcut do
  @moduledoc """
  Components for the WikWeb application.
  """
  use Phoenix.Component
  use LexWeb, :live_view

  attr :key, :string, default: nil
  attr :class, :string, default: nil
  slot :inner_block, required: true

  def render(%{key: key} = assigns) when is_binary(key) do
    ~H"""
    <div
      class={"relative #{@class}"}
      id={"shortcut-#{@key}"}
      phx-hook="ShortcutComponent"
      phx-hook-shortcut-key={@key}
    >
      {render_slot(@inner_block)}

      <span class={[
        "hint",
        "hidden",
        "absolute -top-2 -left-2",
        "flex items-baseline",
        "px-[0.5em] gap-[0.125em]",
        "rounded shadow-sm",
        "text-xs leading-none text-nowrap",
        "bg-emerald-700 text-white",
        "font-mono"
      ]}>
        <span>alt</span>
        <span>+</span>
        <b class="text-sm">{@key}</b>
      </span>
    </div>
    """
  end

  def render(assigns) do
    ~H"""
    {render_slot(@inner_block)}
    """
  end
end
