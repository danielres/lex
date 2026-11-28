defmodule LexWeb.PresencesLive do
  use LexWeb, :live_view

  alias Lex.Accounts.Presence
  alias LexWeb.Components.Avatar
  alias LexWeb.Components.Dropdown
  alias LexWeb.Router.Path

  @impl true
  def mount(_params, %{"scope" => scope}, socket) do
    presence = Presence.from_scope(scope)
    room = "presences/space/#{presence.space_id}"

    if connected?(socket) do
      :ok = Group.monitor(:lex, room)
      :ok = Group.join(:lex, room, presence)
    end

    socket = socket |> assign(scope: scope, room: room) |> refresh_presences()
    {:ok, socket, layout: false}
  end

  @impl true
  def handle_info({:group, _events, _info}, socket) do
    {:noreply, refresh_presences(socket)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div
      inert={@presences == []}
      class={[
        "transition",
        @presences == [] && "opacity-0",
        @presences != [] && "opacity-100"
      ]}
    >
      <Dropdown.render id="navbar-presences-dropdown">
        <span class="sr-only">Online now</span>
        <div class="clickable">
          <.avatar_stack presences={@presences} />
        </div>

        <:content>
          <Dropdown.wrapper class="max-w-[calc(100vw-2rem)] w-64">
            <h3 class="small-caps">Online now</h3>
            <.presence_list scope={@scope} presences={@presences} />
          </Dropdown.wrapper>
        </:content>
      </Dropdown.render>
    </div>
    """
  end

  attr :presences, :list, required: true
  attr :limit, :integer, default: 4

  defp avatar_stack(assigns) do
    assigns =
      assigns
      |> assign(overflow: length(assigns.presences) - assigns.limit)

    ~H"""
    <ul
      id="presences-list"
      class="avatar-group -space-x-3 relative"
      phx-hook="AutoAnimate"
    >
      <li
        :for={presence <- Enum.take(@presences, @limit)}
        data-testid="presence"
        id={"presence-#{presence.membership_id}"}
      >
        <Avatar.render user={presence} />
      </li>

      <li :if={@overflow > 0}>
        <Avatar.frame content_class="bg-info">
          <span class="font-bold">+{@overflow}</span>
        </Avatar.frame>
      </li>
    </ul>
    """
  end

  attr :presences, :list, required: true
  attr :scope, :map, required: true

  defp presence_list(assigns) do
    ~H"""
    <ul
      :if={@presences != []}
      class="space-y-2 relative"
      id="presences-details-list"
      phx-hook="AutoAnimate"
    >
      <li :for={presence <- @presences} id={"presence-details-#{presence.membership_id}"}>
        <.link
          class="clickable flex items-center gap-2"
          data-testid="presence-profile"
          navigate={Path.to(@scope, presence)}
        >
          <Avatar.render user={presence} />
          <span class="min-w-0 wrap-break-word text-sm">{presence.display_name}</span>
        </.link>
      </li>
    </ul>
    """
  end

  defp refresh_presences(socket) do
    %{room: room, scope: %{user: %{id: viewer_id}}} = socket.assigns

    presences =
      :lex
      |> Group.members(room)
      |> Enum.map(fn {_pid, presence} -> presence end)
      |> Enum.reject(&(&1.user_id == viewer_id))
      |> Enum.uniq_by(& &1.membership_id)
      |> Enum.sort_by(& &1.display_name)

    assign(socket, :presences, presences)
  end
end
