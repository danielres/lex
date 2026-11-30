defmodule LexWeb.Components.Drawer do
  use LexWeb, :html

  attr :open?, :boolean, required: true
  attr :close_event, :string, required: true
  slot :aside_start, required: true
  slot :aside_end, required: false
  slot :inner_block, required: true

  def render(assigns) do
    ~H"""
    <div
      class={[
        "flex flex-1 flex-col",
        "sm:grid sm:grid-cols-[auto_minmax(0,1fr)]",
        "min-h-0 "
      ]}
      data-drawer-open={to_string(@open?)}
      data-testid="drawer"
    >
      <div class={[
        "order-2",
        "flex flex-col",
        "max-sm:flex-1",
        "min-w-0",
        "min-h-0"
      ]}>
        {render_slot(@inner_block)}
      </div>

      <.backdrop
        close_event={@close_event}
        open?={@open?}
      />

      <div class={[
        "sm:bg-base-300/40",
        "sm:border-r sm:border-base-content/20"
      ]}>
        <div class={[
          "h-full flex flex-col",
          "max-sm:z-50",
          @open? && "w-42",
          !@open? && "w-12 overflow-hidden",
          "max-sm:fixed",
          "max-sm:inset-0",
          "max-sm:bg-base-300/50 max-sm:backdrop-blur-lg",
          "max-sm:border-r max-sm:border-base-content/30",
          "sm:sticky",
          "sm:top-0",
          "sm:self-start",
          !@open? && "max-sm:-left-13",
          "transition-[width] translition-[left] duration-200 ease-in-out",
          "p-2 pt-4"
        ]}>
          <div class="grid gap-1.5">
            {render_slot(@aside_start)}
          </div>

          <div :if={@aside_end != []} class="grid gap-1.5 mt-auto">
            {render_slot(@aside_end)}
          </div>
        </div>
      </div>
    </div>
    """
  end

  def backdrop(assigns) do
    ~H"""
    <button
      type="button"
      phx-click={@close_event}
      aria-label="open sidebar"
      class={[
        "sm:hidden",
        "cursor-pointer",
        !@open? && "pointer-events-none",
        "transition",
        @open? && "bg-base-200/50",
        "fixed",
        "inset-0",
        "z-40"
      ]}
    ></button>
    """
  end
end
