defmodule LexWeb.AdminLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias __MODULE__, as: This
  alias Lex.Access.Telegram.Bot
  alias Lex.Access.Telegram.Groups
  alias Lex.Scope
  alias LexWeb.Live.WhitelistedEmails
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:whitelisted_emails, WhitelistedEmails, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    scope = socket.assigns.scope

    socket =
      if scope |> Scope.space_owner?() do
        if connected?(socket), do: Bot.subscribe_groups()

        socket
        |> delegate_mount(params, session)
        |> WhitelistedEmails.open()
        |> assign(:bot_username, Bot.username())
        |> reload_groups()
      else
        socket |> redirect(to: Path.members(scope))
      end

    {:ok, socket}
  end

  defp reload_groups(socket) do
    scope = socket.assigns.scope

    groups = Groups.connections(scope)
    connected_ids = Enum.map(groups, & &1.source_id)

    socket
    |> assign(:groups, groups)
    |> assign_async(
      :discovery,
      fn ->
        {:ok, %{discovery: Groups.discover(scope, connected_ids)}}
      end,
      reset: true
    )
  end

  @impl true
  def handle_info({Bot, :groups_changed}, socket), do: {:noreply, reload_groups(socket)}

  @impl true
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
      :ok -> {:noreply, reload_groups(socket)}
      _ -> {:noreply, Toast.put_toast(socket, :error, "Could not update group access.")}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <This.Layout.page active={:access} flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <section data-testid="telegram-groups" class="mb-5 rounded border border-base-300 p-4">
        <h2 class="font-semibold">Telegram groups</h2>
        <p class="mt-1 text-sm opacity-70">
          Link Telegram, then add {@bot_username || "the bot"} as an administrator to a group you created.
          Connecting a group gives all its members access to this space.
        </p>
        <h3 :if={@groups != []} class="mt-4 text-sm font-semibold">Connected</h3>
        <div :for={link <- @groups} class="mt-3 flex flex-wrap items-center gap-2">
          <span class="mr-auto">{link.source.title}</span>
          <button
            type="button"
            class="btn btn-sm"
            id={"disconnect-#{link.id}"}
            data-testid="disconnect"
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
        <div aria-live="polite" class="mt-4">
          <.async_result :let={discovery} assign={@discovery}>
            <:loading>
              <p class="text-sm opacity-70">Checking Telegram groups…</p>
            </:loading>
            <:failed>
              <p class="text-sm text-warning">Could not load Telegram groups. Reload to try again.</p>
            </:failed>
            <h3 :if={discovery.groups != []} class="text-sm font-semibold">Available</h3>
            <div :for={item <- discovery.groups} class="mt-2 flex items-center justify-between">
              {item.title}
              <button
                type="button"
                class="btn btn-primary btn-sm"
                id={"connect-#{item.id}"}
                data-testid="connect"
                phx-click="connect"
                phx-value-id={item.id}
                data-confirm="Give all group members access to this space?"
              >Connect</button>
            </div>
            <p
              :if={discovery.incomplete?}
              data-testid="discovery-incomplete"
              class="mt-2 text-sm text-warning"
            >
              Telegram could not verify some groups. Reload to try again.
            </p>
          </.async_result>
        </div>
      </section>
      <section class="rounded border border-base-300 p-4">
        <WhitelistedEmails.render whitelisted_emails={@whitelisted_emails} />
      </section>
    </This.Layout.page>
    """
  end
end
