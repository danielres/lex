defmodule LexWeb.MembersLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias __MODULE__, as: This
  alias Lex.Accounts.Membership
  alias LexWeb.Live.WhitelistedEmails
  alias LexWeb.UI

  delegate(:memberships, This.Memberships, info: :all)
  delegate(:whitelisted_emails, WhitelistedEmails, info: :all)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    if connected?(socket), do: Membership.subscribe_profiles(socket.assigns.scope)

    socket = socket |> delegate_mount(params, session)
    {:ok, socket}
  end

  @impl true
  def render(assigns) do
    managing? = assigns.whitelisted_emails.open? and can?(assigns.scope, :manage_members)
    assigns = assign(assigns, :managing?, managing?)

    ~H"""
    <Layouts.app
      active="members"
      flash={@flash}
      scope={@scope}
      socket={@socket}
      ui={@ui}
    >
      <:page_head>
        <Layouts.page_head dialog?={@managing?} collapse?={@managing?}>
          <:crumb><span class="opacity-80">Members</span></:crumb>
          <:title>Overview</:title>
          <:actions>
            <WhitelistedEmails.button_toggle
              whitelisted_emails={@whitelisted_emails}
              scope={@scope}
            />
          </:actions>
          <:dialog :if={@managing?}>
            <WhitelistedEmails.render whitelisted_emails={@whitelisted_emails} />
          </:dialog>
        </Layouts.page_head>
      </:page_head>

      <This.Memberships.render memberships={@memberships} scope={@scope} />
    </Layouts.app>
    """
  end
end
