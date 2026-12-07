defmodule LexWeb.PageLive.Topic.Taggings do
  use LexWeb, :live_view
  use LiveDelegate, path: [:variant_data, :taggings]

  alias Ash.Notifier.Notification
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Live.Tagging.Sorting
  alias LexWeb.Live.Tagging.TopicTaggings

  def after_load(socket) do
    scope = socket.assigns.scope
    sorting = Sorting.load(scope, socket.assigns.local_settings, :topic_taggings)
    socket = subscribe_to_taggings(socket)

    case reload(socket, sorting) do
      {:ok, socket} -> socket
      {:error, error} -> raise error
    end
  end

  @impl true
  def handle_event("sort", %{"by" => by}, socket) do
    current_sorting = socket.assigns.variant_data.taggings.sorting

    with {:ok, sorting} <- Sorting.change(current_sorting, by),
         {:ok, updated} <- reload(socket, sorting) do
      {:noreply, Sorting.persist(updated, :topic_taggings, sorting)}
    else
      _error -> {:noreply, socket}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(
        %Notification{resource: Tagging, data: %{topic_id: id}},
        %{assigns: %{variant_data: %{resource: %Topic{id: id}, taggings: %{sorting: sorting}}}} =
          socket
      ) do
    case reload(socket, sorting) do
      {:ok, updated} -> {:noreply, updated}
      {:error, _error} -> {:noreply, socket}
    end
  end

  def handle_info(_notification, socket), do: {:noreply, socket}

  attr :scope, Lex.Scope, required: true
  attr :taggings, :map, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <section class="space-y-2">
      <div
        :if={@taggings.list |> length() > 2}
        class="flex justify-end gap-1"
      >
        <Components.sort_controls_dropdown
          alpha_label="Name"
          sorting={@taggings.sorting}
          taggings={@taggings.list}
        />
      </div>

      <TopicTaggings.render member_taggings={@taggings.list} scope={@scope} />
    </section>
    """
  end

  defp subscribe_to_taggings(socket) do
    subscription = Tagging.pub_sub_topic(socket.assigns.variant_data.resource)
    previous = socket.assigns[:topic_taggings_subscription]

    if connected?(socket) && subscription != previous do
      if previous, do: Phoenix.PubSub.unsubscribe(Lex.PubSub, previous)
      Phoenix.PubSub.subscribe(Lex.PubSub, subscription)
      assign(socket, :topic_taggings_subscription, subscription)
    else
      socket
    end
  end

  defp reload(socket, sorting) do
    scope = socket.assigns.scope
    data = socket.assigns.variant_data

    with {:ok, member_taggings} <- Tagging.present_for_topic(data.resource, sorting, scope: scope) do
      {:ok, delegate_assign(socket, %{list: member_taggings, sorting: sorting})}
    end
  end
end
