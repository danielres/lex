defmodule LexWeb.HelpLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias LexWeb.Layouts
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    socket = socket |> delegate_mount(params, session)
    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      active="help"
      flash={@flash}
      scope={@scope}
      socket={@socket}
      ui={@ui}
    >
      <:page_head>
        <Layouts.page_head>
          <:crumb>
            <%!-- <.link --%>
            <%!--   navigate={Path.help(@scope)} --%>
            <%!--   class="clickable" --%>
            <%!-- > --%>
            <%!--   Help --%>
            <%!-- </.link> --%>
            <span class="opacity-80">Help</span>
          </:crumb>
          <:title>
            Overview
          </:title>
        </Layouts.page_head>
      </:page_head>

      <%!-- TODO: add help / docs --%>
    </Layouts.app>
    """
  end
end
