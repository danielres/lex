defmodule LexWeb.AdminLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias __MODULE__, as: This
  alias Lex.Accounts.Membership
  alias Lex.Scope
  alias LexWeb.Live.WhitelistedEmails
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:whitelisted_emails, WhitelistedEmails, info: :all)
  delegate(:telegram_groups, This.TelegramGroups, info: :all)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    scope = socket.assigns.scope

    socket =
      if scope |> Scope.space_owner?() do
        socket
        |> delegate_mount(params, session)
        |> mount_whitelist()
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

  @impl true
  def render(assigns) do
    ~H"""
    <This.Layout.page active={:access} flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <section
        :if={@telegram_groups.enabled?}
        data-testid="telegram-groups"
        class="mb-5 rounded border border-base-300 p-4"
      >
        <This.TelegramGroups.render
          telegram_groups={@telegram_groups}
          discovery={@telegram_group_discovery}
        />
      </section>
      <section :if={@whitelisted_emails.open?} class="rounded border border-base-300 p-4">
        <WhitelistedEmails.render whitelisted_emails={@whitelisted_emails} />
      </section>
    </This.Layout.page>
    """
  end
end
