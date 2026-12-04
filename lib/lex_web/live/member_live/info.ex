defmodule LexWeb.MemberLive.Info do
  use LexWeb, :live_view
  use LiveDelegate, path: [:info]

  alias Lex.Accounts.Membership
  alias LexWeb.Components.ResourceInfo
  alias LexWeb.Layouts
  alias LexWeb.Live.PageEditor

  @impl true
  def handle_event("toggle", _params, socket) do
    live_action = if socket.assigns.live_action == :info, do: :show, else: :info
    socket = socket |> PageEditor.transition(&assign(&1, :live_action, live_action))

    {:noreply, socket}
  end

  attr :member, Membership, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <ResourceInfo.container>
      <div data-testid="member-info">Member for: {Utils.Time.relative(@member.inserted_at)}</div>
    </ResourceInfo.container>
    """
  end

  attr :active?, :boolean, required: true

  def button_toggle(assigns) do
    ~H"""
    <Layouts.action_button
      title="Member info"
      active?={@active?}
      icon="hero-information-circle-micro"
      data-testid="member-info-toggle"
      phx-click={delegate_event("toggle")}
    />
    """
  end
end
