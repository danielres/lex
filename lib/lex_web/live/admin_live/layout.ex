defmodule LexWeb.AdminLive.Layout do
  use LexWeb, :html

  alias LexWeb.Layouts
  alias LexWeb.Router.Path

  attr :active, :atom, values: [:access, :privileges], required: true
  attr :flash, :map, required: true
  attr :scope, :map, required: true
  attr :socket, :any, required: true
  attr :ui, :map, required: true
  slot :inner_block, required: true

  def page(assigns) do
    ~H"""
    <Layouts.app active="admin" flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <:page_head>
        <Layouts.page_head>
          <:title>Admin</:title>
        </Layouts.page_head>
      </:page_head>
      <nav aria-label="Admin" class="tabs tabs-border mb-5">
        <.link
          :for={
            {tab, label, path} <- [
              {:access, "Access", Path.admin(@scope)},
              {:privileges, "Privileges", Path.admin_privileges(@scope)}
            ]
          }
          navigate={path}
          aria-current={if @active == tab, do: "page"}
          class={["tab", @active == tab && "tab-active font-semibold"]}
        >
          {label}
        </.link>
      </nav>
      {render_slot(@inner_block)}
    </Layouts.app>
    """
  end
end
