defmodule LexWeb.MembersLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias __MODULE__, as: This
  alias LexWeb.UI

  delegate(:memberships, This.Memberships, info: false)
  delegate(:whitelisted_emails, LexWeb.AdminLive.WhitelistedEmails, info: false)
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
        <Layouts.page_head dialog?={@whitelisted_emails.open?} collapse?={@whitelisted_emails.open?}>
          <:crumb><span class="opacity-80">Members</span></:crumb>
          <:title>Overview</:title>
          <:actions>
            <LexWeb.AdminLive.WhitelistedEmails.button_toggle
              whitelisted_emails={@whitelisted_emails}
              scope={@scope}
            />
          </:actions>
          <:dialog :if={@whitelisted_emails.open?}>
            <LexWeb.AdminLive.WhitelistedEmails.render whitelisted_emails={@whitelisted_emails} />
          </:dialog>
        </Layouts.page_head>
      </:page_head>

      <This.Memberships.render memberships={@memberships} scope={@scope} />
    </Layouts.app>
    """
  end
end
