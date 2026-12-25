defmodule LexWeb.Components.Tabs do
  use LexWeb, :html

  attr :class, :string, default: "space-y-1"
  attr :id, :string, required: true
  attr :selected, :atom, required: true

  slot :tabs, required: true
  slot :inner_block, required: true

  def render(assigns) do
    ~H"""
    <div class={@class}>
      <div class="overflow-x-auto">
        <div class="tabs flex-nowrap gap-1">
          {render_slot(@tabs)}
        </div>
      </div>

      <div
        class="relative"
        id={"#{@id}-content"}
        phx-hook="AutoAnimate"
        data-auto-animate-resize-only
      >
        <div id={"#{@id}-panel-#{@selected}"} class="top-0! left-0!">
          {render_slot(@inner_block)}
        </div>
      </div>
    </div>
    """
  end

  attr :active?, :boolean, required: true
  attr :class, :string, default: ""
  attr :rest, :global

  slot :action do
    attr :id, :string, required: true
  end

  slot :inner_block, required: true

  def tab(assigns) do
    ~H"""
    <div class={[
      "tab shrink-0 flex-nowrap px-0 transition-colors hover:bg-base-100/30",
      @active? && "tab-active bg-base-100/30"
    ]}>
      <button
        type="button"
        class={["h-full cursor-pointer whitespace-nowrap px-3 not-last:pr-1", @class]}
        aria-pressed={to_string(@active?)}
        {@rest}
      >
        {render_slot(@inner_block)}
      </button>

      <div
        :for={action <- @action}
        id={action.id}
        class="relative pr-1"
        phx-hook="AutoAnimate"
        data-auto-animate-resize-only
      >
        {render_slot(action)}
      </div>
    </div>
    """
  end
end
