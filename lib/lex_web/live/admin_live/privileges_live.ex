defmodule LexWeb.AdminLive.PrivilegesLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Lex.Access
  alias Lex.Scope
  alias LexWeb.AdminLive.Layout
  alias LexWeb.AdminLive.Memberships
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:memberships, Memberships, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    scope = socket.assigns.scope

    socket =
      if Scope.space_owner?(scope) do
        socket = delegate_mount(socket, params, session)
        origins = Access.origins(scope, socket.assigns.memberships)
        assign(socket, :origins, origins)
      else
        redirect(socket, to: Path.members(scope))
      end

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layout.page active={:privileges} flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <Memberships.render memberships={@memberships} scope={@scope} origins={@origins} />
    </Layout.page>
    """
  end
end
