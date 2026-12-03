defmodule LexWeb.MemberLive.Taggings.Sorting do
  use LexWeb, :live_view
  use LiveDelegate, path: [:taggings, :sorting]

  alias LexWeb.Live.PageEditor
  alias Lex.Topics.Tagging
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Live.Tagging.Sorting

  def on_mount(_params, _session, socket) do
    delegate_assign(socket, Sorting.load(socket, :member_taggings))
  end

  @impl true
  def handle_event("start", _params, socket) do
    socket = socket |> PageEditor.transition(&assign(&1, :live_action, :sort_taggings))

    {:noreply, socket}
  end

  def handle_event("sort", %{"by" => by}, socket) do
    case Sorting.change(socket.assigns.taggings.sorting, by) do
      {:ok, sorting} ->
        scope = socket.assigns.scope
        profile = socket.assigns.profile
        {:ok, taggings} = scope |> Tagging.profile(profile, sorting)

        socket =
          socket
          |> delegate_assign(sorting)
          |> update(:taggings, &Map.put(&1, :list, taggings))
          |> Sorting.persist(:member_taggings, sorting)

        {:noreply, socket}

      :error ->
        {:noreply, socket}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Components.sort_controls
      alpha_label="Topic name"
      event={delegate_event("sort")}
      sorting={@sorting}
    />
    """
  end
end
