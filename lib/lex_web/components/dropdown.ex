defmodule LexWeb.Components.Dropdown do
  use LexWeb, :html

  attr :class, :string, default: ""
  attr :content_class, :string, default: ""
  attr :id, :string, required: true
  attr :open?, :boolean, default: false

  slot :inner_block, required: true
  slot :content, required: true

  def render(assigns) do
    ~H"""
    <button
      type="button"
      class={[
        "cursor-pointer",
        @class
      ]}
      popovertarget={@id}
      style={"anchor-name:--anchor-#{@id}"}
    >
      {render_slot(@inner_block)}
    </button>

    <div
      class={[
        "dropdown",
        @open? && "dropdown-open",
        @content_class
      ]}
      popover
      id={@id}
      style={"position-anchor:--anchor-#{@id}"}
    >
      {render_slot(@content)}
    </div>
    """
  end

  slot :inner_block, required: true
  attr :class, :string, default: ""

  def wrapper(assigns) do
    ~H"""
    <div class={[
      "bg-base-300",
      "overflow-hidden",
      "px-4 py-3 mr-4 mt-5",
      "rounded-box",
      "shadow-lg",
      "border border-base-content/30",
      "grid gap-2",
      @class
    ]}>
      {render_slot(@inner_block)}
    </div>
    """
  end
end
