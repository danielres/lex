defmodule LexWeb.Components.Tabs do
  use LexWeb, :html

  attr :class, :string, default: "space-y-1"
  attr :id, :string, required: true
  attr :label_class, :string, default: ""
  attr :selected, :atom, required: true
  attr :on_select, :string, required: true

  slot :tab, required: true do
    attr :key, :atom, required: true
    attr :testid, :string
  end

  slot :action do
    attr :key, :atom, required: true
  end

  slot :inner_block, required: true

  def render(assigns) do
    ~H"""
    <div class={@class}>
      <div class="overflow-x-auto">
        <div class="tabs flex-nowrap gap-1">
          <div
            :for={tab <- @tab}
            class={[
              "tab shrink-0 flex-nowrap px-0 transition-colors hover:bg-base-100/30",
              tab.key == @selected && "tab-active bg-base-100/30"
            ]}
          >
            <button
              type="button"
              class={[
                "h-full cursor-pointer whitespace-nowrap px-3 not-last:pr-1",
                @label_class
              ]}
              aria-pressed={to_string(tab.key == @selected)}
              data-testid={tab[:testid]}
              phx-click={@on_select}
              phx-value-tab={tab.key}
            >
              {render_slot(tab)}
            </button>

            <div :for={action <- @action} :if={action.key == tab.key} class="pr-1">
              {render_slot(action)}
            </div>
          </div>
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
end
