defmodule LexWeb.AdminLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias __MODULE__, as: This
  alias Lex.Access.Telegram.Bot
  alias Lex.Access.Telegram.Groups
  alias Lex.Accounts.Membership
  alias Lex.Scope
  alias LexWeb.Live.WhitelistedEmails
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:whitelisted_emails, WhitelistedEmails, info: :all)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    scope = socket.assigns.scope

    socket =
      if scope |> Scope.space_owner?() do
        socket
        |> delegate_mount(params, session)
        |> mount_whitelist()
        |> mount_telegram()
      else
        socket |> redirect(to: Path.members(scope))
      end

    {:ok, socket}
  end

  defp mount_whitelist(socket) do
    if socket.assigns.whitelisted_emails.enabled? do
      if connected?(socket), do: Membership.subscribe_profiles(socket.assigns.scope)
      WhitelistedEmails.open(socket)
    else
      socket
    end
  end

  defp mount_telegram(socket) do
    if Lex.ProviderConfig.telegram_auth_enabled?() do
      if connected?(socket), do: Bot.subscribe_groups()

      socket
      |> assign(:telegram?, true)
      |> assign(:bot_username, Bot.username())
      |> reload_groups()
    else
      assign(socket, :telegram?, false)
    end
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
  def handle_event(event, _, %{assigns: %{telegram?: false}} = socket)
      when event in ["connect", "disconnect"],
      do: {:noreply, socket}

  def handle_event(event, %{"id" => id}, socket)
      when event in ["connect", "disconnect"] do
    scope = socket.assigns.scope

    result =
      case event do
        "connect" -> Groups.connect(scope, id)
        "disconnect" -> Groups.disconnect(scope, id)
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

  @impl true
  def render(assigns) do
    ~H"""
    <This.Layout.page active={:access} flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <section
        :if={@telegram?}
        data-testid="telegram-groups"
        class="mb-5 rounded border border-base-300 p-4"
      >
        <h2 class="font-semibold">Telegram groups</h2>
        <p class="mt-1 text-sm opacity-70">
          Link Telegram, then add {@bot_username || "the bot"} to a Telegram group you own.
          Connecting the group lets its members join this space.
        </p>
        <.bot_roles />
        <h3 :if={@groups != []} class="mt-4 text-sm font-semibold">Connected</h3>
        <.group_row :for={link <- @groups} group={link.source}>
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
                phx-click="connect"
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
      </section>
      <section :if={@whitelisted_emails.open?} class="rounded border border-base-300 p-4">
        <WhitelistedEmails.render whitelisted_emails={@whitelisted_emails} />
      </section>
    </This.Layout.page>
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
