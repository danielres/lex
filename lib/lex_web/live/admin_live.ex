defmodule LexWeb.AdminLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias LexWeb.Components.Shortcut
  alias Lex.Scope
  alias LexWeb.AdminLive.Invites
  alias LexWeb.AdminLive.Memberships
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:invites, Invites, info: false)
  delegate(:memberships, Memberships, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    scope = socket.assigns.scope

    socket =
      if scope |> Scope.space_owner?() do
        socket |> delegate_mount(params, session)
      else
        socket |> redirect(to: Path.members(scope))
      end

    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      active="admin"
      flash={@flash}
      scope={@scope}
      socket={@socket}
      ui={@ui}
    >
      <:page_head>
        <Layouts.page_head
          collapse?={@invites.open?}
          dialog?={@invites.open?}
        >
          <:crumb><span class="opacity-80">Admin</span></:crumb>
          <:title>Members</:title>

          <:dialog :if={@invites.open?}>
            <Invites.render invites={@invites} />
          </:dialog>

          <:actions>
            <Shortcut.render key="a">
              <Invites.button_toggle invites={@invites} scope={@scope} />
            </Shortcut.render>
          </:actions>
        </Layouts.page_head>
      </:page_head>

      <Memberships.render memberships={@memberships} scope={@scope} />
    </Layouts.app>
    """
  end
end
