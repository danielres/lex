defmodule LexWeb.AdminLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias __MODULE__, as: This
  alias LexWeb.Components.Shortcut
  alias Lex.Scope
  alias Lex.Access.Telegram.Groups
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:whitelisted_emails, This.WhitelistedEmails, info: false)
  delegate(:memberships, This.Memberships, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    scope = socket.assigns.scope

    socket =
      if scope |> Scope.space_owner?() do
        socket |> delegate_mount(params, session) |> reload_groups()
      else
        socket |> redirect(to: Path.members(scope))
      end

    {:ok, socket}
  end

  defp reload_groups(socket) do
    scope = socket.assigns.scope

    assign(socket,
      groups: Groups.connections(scope),
      available: [],
      origins: Groups.provenance(scope)
    )
  end

  @impl true
  def handle_event("discover", _, socket) do
    candidates = Groups.discover(socket.assigns.scope)
    ids = Enum.map(socket.assigns.groups, & &1.source_id)
    {:noreply, assign(socket, :available, Enum.reject(candidates, &(&1.id in ids)))}
  end

  def handle_event(event, %{"id" => id}, socket)
      when event in ["connect", "disconnect", "disable_source"] do
    scope = socket.assigns.scope

    result =
      case event do
        "connect" -> Groups.connect(scope, id)
        "disconnect" -> Groups.disconnect(scope, id)
        "disable_source" -> Groups.disable(scope, id)
      end

    case result do
      :ok -> {:noreply, socket |> reload_groups() |> This.Memberships.reload()}
      _ -> {:noreply, put_flash(socket, :error, "Could not update group access.")}
    end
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
          collapse?={@whitelisted_emails.open?}
          dialog?={@whitelisted_emails.open?}
        >
          <:crumb><span class="opacity-80">Admin</span></:crumb>
          <:title>Members</:title>

          <:dialog :if={@whitelisted_emails.open?}>
            <This.WhitelistedEmails.render whitelisted_emails={@whitelisted_emails} />
          </:dialog>

          <:actions>
            <Shortcut.render key="a">
              <This.WhitelistedEmails.button_toggle
                whitelisted_emails={@whitelisted_emails}
                scope={@scope}
              />
            </Shortcut.render>
          </:actions>
        </Layouts.page_head>
      </:page_head>

      <details class="mb-5 rounded border border-base-300 p-4">
        <summary class="cursor-pointer font-semibold">Telegram groups</summary>
        <p class="my-3 text-sm">
          Link Telegram, then add the bot as an administrator to a group you created. Connecting gives every group member access.
        </p>
        <button type="button" class="btn btn-sm btn-info" id="discover-groups" phx-click="discover">Find my groups</button>
        <div :for={item <- @available} class="mt-2 flex items-center justify-between">
          {item.title}
          <button
            type="button"
            class="btn btn-primary btn-sm"
            id={"connect-#{item.id}"}
            phx-click="connect"
            phx-value-id={item.id}
            data-confirm="Give all group members access to this space?"
          >Connect</button>
        </div>
        <div :for={link <- @groups} class="mt-3 flex flex-wrap items-center gap-2">
          <span class="mr-auto">{link.source.title}</span>
          <button
            type="button"
            class="btn btn-sm"
            id={"disconnect-#{link.id}"}
            phx-click="disconnect"
            phx-value-id={link.source_id}
            data-confirm="Remove this group’s access to this space?"
          >
            Disconnect
          </button>
          <button
            :if={link.source.claimed_by_user_id == @scope.user.id}
            type="button"
            class="btn btn-error btn-sm"
            id={"disable-#{link.id}"}
            phx-click="disable_source"
            phx-value-id={link.source_id}
            data-confirm="Permanently disable this source in every connected space?"
          >Disable everywhere</button>
        </div>
      </details>
      <This.Memberships.render memberships={@memberships} scope={@scope} origins={@origins} />
    </Layouts.app>
    """
  end
end
