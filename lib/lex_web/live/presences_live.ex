defmodule LexWeb.PresencesLive do
  use LexWeb, :live_view

  alias Ash.Notifier.Notification
  alias Lex.Access.Changes
  alias Lex.Accounts.Membership
  alias Lex.Accounts.Presence
  alias LexWeb.Components.Avatar
  alias LexWeb.Components.Dropdown
  alias LexWeb.Router.Path

  @impl true
  def mount(_params, %{"scope" => scope}, socket) do
    presence = Presence.from_scope(scope)
    room = room_key(presence.space_id)

    socket =
      socket
      |> assign(:scope, scope)
      |> assign(:room, room)
      |> assign(:other_rooms, %{})
      |> assign(:presences_by_room, %{})

    socket =
      if connected?(socket) do
        :ok = Changes.subscribe(scope)
        :ok = Membership.subscribe_access(scope)
        :ok = Group.monitor(:lex, room)
        :ok = Group.join(:lex, room, presence)
        refresh_access(socket)
      else
        socket
      end

    {:ok, refresh_rooms(socket, [room]), layout: false}
  end

  @impl true
  def handle_info({Changes, _space_ids}, socket), do: {:noreply, refresh_access(socket)}

  def handle_info({:group, events, _info}, socket) do
    %{room: current_room, other_rooms: other_rooms} = socket.assigns

    rooms =
      events
      |> Enum.map(& &1.key)
      |> Enum.uniq()
      |> Enum.filter(&(&1 == current_room || Map.has_key?(other_rooms, &1)))

    {:noreply, refresh_rooms(socket, rooms)}
  end

  def handle_info(%Notification{resource: Membership, data: %{user_id: user_id}}, socket)
      when user_id == socket.assigns.scope.user.id do
    {:noreply, refresh_access(socket)}
  end

  @impl true
  def render(assigns) do
    presences = Map.fetch!(assigns.presences_by_room, assigns.room)

    other_spaces =
      assigns.other_rooms
      |> Enum.map(fn {room, space} -> {space, Map.fetch!(assigns.presences_by_room, room)} end)
      |> Enum.reject(fn {_space, members} -> members == [] end)
      |> Enum.sort_by(fn {space, _members} -> {String.downcase(space.name), space.id} end)

    other_count =
      other_spaces
      |> Enum.flat_map(fn {_space, members} -> Enum.map(members, & &1.user_id) end)
      |> Enum.uniq()
      |> length()

    visible? = presences != [] || other_count > 0

    assigns =
      assigns
      |> assign(presences: presences)
      |> assign(other_spaces: other_spaces)
      |> assign(other_count: other_count)
      |> assign(visible?: visible?)

    ~H"""
    <div inert={!@visible?} class={["transition", !@visible? && "opacity-0"]}>
      <Dropdown.render id="navbar-presences-dropdown">
        <span class="sr-only">
          {if @presences == [], do: other_spaces_label(@other_count), else: "Online now"}
        </span>

        <div :if={@presences != []} class="clickable">
          <.avatar_stack id="presences-list" presences={@presences} />
        </div>

        <span
          :if={@presences == [] && @other_count > 0}
          class={[
            "indicator",
            "clickable",
            "mr-2",
            "size-6",
            "flex items-center justify-center",
            "hover:bg-base-100 rounded-full"
          ]}
          aria-hidden="true"
        >
          <%!-- <span class="indicator-item badge badge-xs badge-info">{@other_count}</span> --%>
          <.icon name="hero-wifi-micro" />
        </span>

        <:content>
          <Dropdown.wrapper class="max-w-[calc(100vw-2rem)] w-64">
            <div
              class="-mb-2"
              id="spaces-presences"
              phx-hook="AutoAnimate"
            >
              <h3 class="font-bold small-caps mb-1">Online now</h3>

              <div class="divide-y divide-base-content/20">
                <section :if={@presences != []} class="pb-4">
                  <.presence_list scope={@scope} presences={@presences} />
                </section>

                <section
                  :for={{space, members} <- @other_spaces}
                  class="space-y-1 py-2"
                >
                  <.link
                    class="clickable"
                    data-testid="other-space-presence"
                    navigate={Path.to(space)}
                  >
                    <span class="font-bold small-caps">{space.name}</span>

                    <div class="-ml-1">
                      <.avatar_stack id={"other-space-presences-#{space.id}"} presences={members} />
                    </div>
                  </.link>
                </section>
              </div>
            </div>
          </Dropdown.wrapper>
        </:content>
      </Dropdown.render>
    </div>
    """
  end

  defp other_spaces_label(1), do: "1 person online in other spaces"
  defp other_spaces_label(count), do: "#{count} people online in other spaces"

  attr :id, :string, required: true
  attr :presences, :list, required: true
  attr :limit, :integer, default: 4

  defp avatar_stack(assigns) do
    assigns = assigns |> assign(overflow: length(assigns.presences) - assigns.limit)

    ~H"""
    <ul
      id={@id}
      class="avatar-group -space-x-3 relative"
      phx-hook="AutoAnimate"
    >
      <li
        :for={presence <- Enum.take(@presences, @limit)}
        data-testid="presence"
        id={"#{@id}-#{presence.membership_id}"}
      >
        <Avatar.render for={presence} />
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
          <Avatar.render for={presence} />
          <span class="min-w-0 wrap-break-word text-sm font-bold">
            {presence.display_name}
          </span>
        </.link>
      </li>
    </ul>
    """
  end

  defp refresh_access(socket) do
    %{scope: scope, other_rooms: previous_rooms} = socket.assigns
    other_rooms = authorized_rooms(scope)
    removed = Map.keys(previous_rooms) -- Map.keys(other_rooms)
    added = Map.keys(other_rooms) -- Map.keys(previous_rooms)

    Enum.each(removed, &Group.demonitor(:lex, &1))
    Enum.each(added, &Group.monitor(:lex, &1))

    socket
    |> assign(:other_rooms, other_rooms)
    |> update(:presences_by_room, &Map.drop(&1, removed))
    |> refresh_rooms(added)
  end

  defp authorized_rooms(scope) do
    user_scope = %{scope | space: nil, membership: nil}

    case Ash.load(scope.user, [memberships: :space], scope: user_scope) do
      {:ok, user} ->
        user.memberships
        |> Enum.filter(&(&1.status == :active && &1.space_id != scope.space.id))
        |> Map.new(&{room_key(&1.space_id), &1.space})

      {:error, _error} ->
        %{}
    end
  end

  defp refresh_rooms(socket, rooms) do
    viewer_id = socket.assigns.scope.user.id

    update(socket, :presences_by_room, fn presences_by_room ->
      Enum.reduce(rooms, presences_by_room, fn room, presences ->
        Map.put(presences, room, room_presences(room, viewer_id))
      end)
    end)
  end

  defp room_presences(room, viewer_id) do
    :lex
    |> Group.members(room)
    |> Enum.map(fn {_pid, presence} -> presence end)
    |> Enum.reject(&(&1.user_id == viewer_id))
    |> Enum.uniq_by(& &1.membership_id)
    |> Enum.sort_by(& &1.display_name)
  end

  defp room_key(space_id), do: "presences/space/#{space_id}"
end
