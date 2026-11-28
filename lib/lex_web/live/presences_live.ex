defmodule LexWeb.PresencesLive do
  use LexWeb, :live_view

  alias LexWeb.Components.Avatar
  alias LexWeb.Components.Dropdown

  @room_key "DEFAULT_TEMP_ROOM"

  @impl true
  def mount(_params, %{"scope" => scope}, socket) do
    user = scope.user

    presence = %{
      id: user.id,
      display_name: user.display_name,
      hue: user.hue
    }

    socket =
      socket
      |> assign(presence: presence)
      |> assign(presences: get_presences(user.id))
      |> assign(scope: scope)

    socket =
      if connected?(socket) do
        :ok = Group.monitor(:lex, @room_key)
        :ok = Group.join(:lex, @room_key, presence)

        assign(socket, :presences, get_presences(user.id))
      else
        socket
      end

    {:ok, socket, layout: false}
  end

  @impl true
  def handle_info({:group, _events, _info}, socket) do
    socket = socket |> assign(presences: get_presences(socket.assigns.scope.user.id))

    {:noreply, socket}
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

  defp avatar_stack(assigns) do
    ~H"""
    <ul
      id="presences-list"
      class="avatar-group -space-x-3 relative"
      phx-hook="AutoAnimate"
    >
      <li
        :for={presence <- Enum.take(@presences, 4)}
        data-testid="presence"
        id={"presence-#{presence.id}"}
      >
        <Avatar.render user={presence} />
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
      <li :for={presence <- @presences} class="flex items-center gap-2">
        <Avatar.render user={presence} />
        <span class="min-w-0 wrap-break-word text-sm">{presence.display_name}</span>
      </li>
    </ul>
    """
  end

  defp get_presences(excluded_user_id) do
    :lex
    |> Group.members(@room_key)
    |> Enum.map(fn {_pid, presence} -> presence end)
    |> Enum.reject(&(&1.id == excluded_user_id))
    |> Enum.uniq_by(& &1.id)
    |> Enum.sort_by(& &1.display_name)
  end
end
