defmodule LexWeb.MembersLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias LexWeb.Components.Shortcut
  alias LexWeb.MembersLive.Invites
  alias LexWeb.MembersLive.Memberships
  alias LexWeb.UI

  delegate(:invites, Invites, info: false)
  delegate(:memberships, Memberships, info: false)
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
      active="members"
      flash={@flash}
      scope={@scope}
      socket={@socket}
      ui={@ui}
    >
      <:page_head>
        <Layouts.page_head dialog?={@invites.open?}>
          <:crumb><span class="opacity-80">Members</span></:crumb>
          <:title>Overview</:title>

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
