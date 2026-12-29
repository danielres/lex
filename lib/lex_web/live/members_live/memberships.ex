defmodule LexWeb.MembersLive.Memberships do
  use LexWeb, :live_view
  use LiveDelegate, path: [:memberships]

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias LexWeb.Components.Avatar
  alias LexWeb.Router.Path

  def on_mount(_params, _session, socket) do
    socket |> reload()
  end

  @impl true
  def handle_info(%Notification{resource: Membership, action: %{name: action}}, socket)
      when action in [:join, :disable, :enable] do
    {:noreply, reload(socket)}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  defp reload(socket) do
    scope = socket.assigns.scope

    entries =
      scope
      |> Membership.list_active!()
      |> Enum.sort_by(&name_sort_key/1)

    socket |> delegate_assign(entries)
  end

  attr :memberships, :list, required: true
  attr :scope, :map, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <div
      class={[
        "autogrid gap-4",
        "relative"
      ]}
      data-testid="memberships"
      id="memberships-list"
      phx-hook="AutoAnimate"
    >
      <.membership
        :for={membership <- @memberships}
        class="rounded border border-base-content/10 bg-card px-4 py-4"
        data-testid="membership"
        id={"memberships-list-#{membership.id}"}
        membership={membership}
        scope={@scope}
      />
    </div>
    """
  end

  attr :membership, Membership, required: true
  attr :scope, :map, required: true
  attr :class, :string, default: ""
  attr :rest, :global

  defp membership(assigns) do
    owner? = assigns.membership.user_id == assigns.scope.space.owner_id
    assigns = assigns |> assign(owner?: owner?)

    ~H"""
    <.link
      class={[
        "flex flex-wrap items-start gap-2",
        "clickable",
        @class
      ]}
      navigate={Path.to(@scope, @membership)}
      {@rest}
    >
      <div class="flex gap-4">
        <Avatar.render for={@membership} size="lg" />
        <div>
          <div class="text-sm">{@membership |> Membership.label()}</div>
          <div :if={@membership.joined_at} class="text-xs">
            Joined {Utils.Time.relative(@membership.joined_at)}
          </div>
        </div>
      </div>

      <span
        :if={@owner?}
        class={[
          "btn btn-xs rounded-full btn-info",
          "pointer-events-none",
          "ml-auto"
        ]}
      >
        Owner
      </span>
    </.link>
    """
  end

  defp name_sort_key(%Membership{display_name: name, inserted_at: at}) do
    {is_nil(name), name, DateTime.to_unix(at, :microsecond)}
  end
end
