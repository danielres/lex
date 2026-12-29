defmodule LexWeb.AdminLive.TelegramGroups do
  use LexWeb, :live_view
  use LiveDelegate, path: [:telegram_groups]

  alias Lex.Access.Telegram
  alias Lex.ProviderConfig

  def on_mount(_params, _session, socket) do
    if ProviderConfig.telegram_auth_enabled?() do
      if connected?(socket), do: Telegram.Bot.subscribe_groups()

      socket
      |> delegate_assign(%{enabled?: true, bot_username: Telegram.Bot.username()})
      |> reload_groups()
    else
      delegate_assign(socket, %{enabled?: false})
    end
  end

  defp reload_groups(socket) do
    scope = socket.assigns.scope
    connections = Telegram.Groups.connections(scope)
    connected_ids = Enum.map(connections, & &1.source_id)

    socket
    |> delegate_assign(:connections, connections)
    |> assign_async(
      :telegram_group_discovery,
      fn ->
        {:ok, %{telegram_group_discovery: Telegram.Groups.discover(scope, connected_ids)}}
      end,
      reset: true
    )
  end

  @impl true
  def handle_info({Telegram.Bot, :groups_changed}, socket), do: {:noreply, reload_groups(socket)}
  def handle_info(_message, socket), do: {:noreply, socket}

  @impl true
  def handle_event(_, _, %{assigns: %{telegram_groups: %{enabled?: false}}} = socket),
    do: {:noreply, socket}

  def handle_event(event, %{"id" => id}, socket)
      when event in ["connect", "disconnect"] do
    scope = socket.assigns.scope

    result =
      case event do
        "connect" -> Telegram.Groups.connect(scope, id)
        "disconnect" -> Telegram.Groups.disconnect(scope, id)
      end

    case result do
      :ok ->
        {:noreply, reload_groups(socket)}

      {:error, :ownership_unverified} ->
        {:noreply, Toast.put_toast(socket, :error, ownership_warning())}

      _ ->
        {:noreply, Toast.put_toast(socket, :error, "Could not update group access.")}
    end
  end

  defp ownership_warning do
    "Telegram couldn’t confirm group ownership. Try again later or make the bot an administrator and retry."
  end

  attr :telegram_groups, :map, required: true
  attr :discovery, :any, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <h2 class="font-semibold">Telegram groups</h2>
    <p class="mt-1 text-sm opacity-70">
      Link Telegram, then add {@telegram_groups.bot_username || "the bot"} to a Telegram group you own.
      Connecting the group lets its members join this space.
    </p>
    <.bot_roles />
    <h3 :if={@telegram_groups.connections != []} class="mt-4 text-sm font-semibold">Connected</h3>
    <.group_row :for={link <- @telegram_groups.connections} group={link.source}>
      <button
        type="button"
        class="btn btn-sm"
        id={"disconnect-#{link.id}"}
        data-testid="disconnect"
        phx-click={delegate_event("disconnect")}
        phx-value-id={link.source_id}
        data-confirm="Remove this group’s access to this space?"
      >
        Disconnect
      </button>
    </.group_row>
    <div aria-live="polite" class="mt-4">
      <.async_result :let={discovery} assign={@discovery}>
        <:loading>
          <p class="text-sm opacity-70">Checking Telegram groups…</p>
        </:loading>
        <:failed>
          <p class="text-sm text-warning">Could not load Telegram groups. Reload to try again.</p>
        </:failed>
        <h3 :if={discovery.groups != []} class="text-sm font-semibold">Available</h3>
        <.group_row :for={group <- discovery.groups} group={group}>
          <button
            type="button"
            class="btn btn-primary btn-sm"
            id={"connect-#{group.id}"}
            data-testid="connect"
            phx-click={delegate_event("connect")}
            phx-value-id={group.id}
            data-confirm="Give all group members access to this space?"
          >Connect</button>
        </.group_row>
        <p
          :if={discovery.incomplete?}
          data-testid="discovery-incomplete"
          class="mt-2 text-sm text-warning"
        >
          {ownership_warning()}
        </p>
      </.async_result>
    </div>
    """
  end

  attr :group, :map, required: true
  slot :inner_block, required: true

  defp group_row(assigns) do
    ~H"""
    <div class="mt-3 flex flex-wrap items-center gap-2">
      <span class="wrap-anywhere">{@group.title}</span>
      <span
        class={["badge badge-sm mr-auto", @group.bot_role == :unavailable && "badge-warning"]}
        data-testid="telegram-bot-role"
      >
        <span class="sr-only">Bot role</span>
        {bot_role_label(@group.bot_role)}
      </span>
      {render_slot(@inner_block)}
    </div>
    """
  end

  defp bot_role_label(:member), do: "Member"
  defp bot_role_label(:administrator), do: "Administrator"
  defp bot_role_label(:unavailable), do: "Unavailable"

  defp bot_roles(assigns) do
    ~H"""
    <details class="mt-2 text-sm">
      <summary class="clickable">Which role should I give the bot?</summary>
      <div class="mt-2 space-y-2">
        <p>
          As a <strong>member</strong>
          with privacy mode on, the bot can’t read ordinary conversations.
          Lex checks membership periodically, so access changes can take time.
          New members may need to click “Refresh access” on Home.
          Telegram doesn’t guarantee these checks will work.
        </p>
        <p>
          As an <strong>administrator</strong>, the bot can read group messages.
          Lex requests only membership updates. Access usually changes as soon as someone joins or leaves.
        </p>
        <p>You can change the bot’s role in Telegram at any time.</p>
      </div>
    </details>
    """
  end
end
