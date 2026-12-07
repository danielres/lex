defmodule LexWeb.PageLive2.Topic do
  use LexWeb, :live_view

  require Ash.Query

  alias Ash.Notifier.Notification
  alias Lex.Topics
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias LexWeb.Components.ResourceInfo
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Live.Tagging.Sorting
  alias LexWeb.Live.Tagging.TopicTaggings
  alias LexWeb.PageLive2.Rename
  alias LexWeb.Router.Path
  alias LexWeb.TopicsLive.Graph

  def after_load(socket) do
    if connected?(socket) && socket.assigns[:variant] != __MODULE__ do
      Phoenix.PubSub.subscribe(Lex.PubSub, "topics:topics")
      Phoenix.PubSub.subscribe(Lex.PubSub, "topics:graphs:#{socket.assigns.scope.space.id}")
    end

    socket = subscribe_to_taggings(socket)

    case reload_member_taggings(socket, socket.assigns.variant_data.sorting) do
      {:ok, socket} -> reload_graph(socket)
      {:error, error} -> raise error
    end
  end

  def resource, do: Topic

  def load(scope, slug, local_settings) do
    sorting = Sorting.load(scope, local_settings, :topic_taggings)

    with {:ok, %Topic{} = topic} <- find_topic(scope, slug),
         {:ok, page} <- scope |> Page.description(topic) do
      {:ok,
       %{
         page: page,
         title: topic.name,
         active_section: "topics",
         variant_data: %{resource: topic, sorting: sorting}
       }}
    else
      {:ok, nil} -> {:redirect, Path.to(scope.space), "Topic not found"}
      {:error, _error} = error -> error
    end
  end

  @impl true
  def handle_event("tagging:sort", %{"by" => by}, socket) do
    current_sorting = socket.assigns.variant_data.sorting

    with {:ok, sorting} <- Sorting.change(current_sorting, by),
         {:ok, updated} <- reload_member_taggings(socket, sorting) do
      {:noreply, Sorting.persist(updated, :topic_taggings, sorting)}
    else
      _error -> {:noreply, socket}
    end
  end

  @impl true
  def handle_info(
        %Notification{resource: Tagging, data: %{topic_id: id}},
        %{assigns: %{variant_data: %{resource: %Topic{id: id}, sorting: sorting}}} = socket
      ) do
    case reload_member_taggings(socket, sorting) do
      {:ok, updated} -> {:noreply, updated}
      {:error, _error} -> {:noreply, socket}
    end
  end

  def handle_info(%{resource: resource, action: %{name: action}}, socket)
      when resource in [Topic, Topics.Graph] and action in [:create, :update, :rename, :destroy],
      do: {:noreply, reload_graph(socket)}

  def handle_info(_notification, socket), do: {:noreply, socket}

  attr :scope, Lex.Scope, required: true

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.topics(@scope)} class="clickable">Topics</.link>
    """
  end

  attr :form, Phoenix.HTML.Form, default: nil
  attr :author, :map, default: nil
  attr :resource, Topic, required: true
  attr :scope, Lex.Scope, required: true

  def info(assigns) do
    ~H"""
    <Rename.render form={@form} label="Topic name" resource={@resource} scope={@scope} />
    <ResourceInfo.created_by
      :if={!@form}
      author={@author}
      data-testid="topic-author"
      inserted_at={@resource.inserted_at}
      scope={@scope}
    />
    """
  end

  attr :scope, Lex.Scope, required: true
  attr :variant_data, :map, required: true
  slot :editor, required: true

  def body(assigns) do
    editor_only? = assigns.live_action in [:editing, :revisions]
    assigns = assigns |> assign(editor_only?: editor_only?)

    ~H"""
    <div
      id="topic-page-panels"
      phx-hook="AutoAnimate"
      class={[
        "relative",
        "sm:grid gap-4",
        "grid-cols-[1fr_auto]"
      ]}
    >
      <div class="space-y-4">
        <div class="description-editor">
          {render_slot(@editor)}
        </div>

        <.taggings
          :if={!@editor_only?}
          member_taggings={@variant_data.member_taggings}
          scope={@scope}
          sorting={@variant_data.sorting}
        />
      </div>

      <aside :if={!@editor_only?} class="min-w-32 max-w-48 text-sm max-md:hidden">
        <Graph.render
          edit?={false}
          focus_topic_id={@variant_data.resource.id}
          graph={@variant_data.graph}
          scope={@scope}
        />
      </aside>
    </div>
    """
  end

  defp taggings(assigns) do
    ~H"""
    <section class="space-y-2">
      <div
        :if={@member_taggings |> length() > 2}
        class="flex justify-end gap-1"
      >
        <Components.sort_controls_dropdown
          alpha_label="Name"
          sorting={@sorting}
          taggings={@member_taggings}
        />
      </div>

      <TopicTaggings.render member_taggings={@member_taggings} scope={@scope} />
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

  defp reload_member_taggings(socket, sorting) do
    scope = socket.assigns.scope
    data = socket.assigns.variant_data

    with {:ok, member_taggings} <- Tagging.present_for_topic(data.resource, sorting, scope: scope) do
      data = Map.merge(data, %{member_taggings: member_taggings, sorting: sorting})
      {:ok, assign(socket, :variant_data, data)}
    end
  end

  defp reload_graph(socket) do
    scope = socket.assigns.scope
    data = socket.assigns.variant_data

    stored_graph = Ash.read_one!(Topics.Graph, scope: scope)
    topics = Ash.read!(Topic, scope: scope)

    children =
      if stored_graph,
        do: Topics.Graph.normalize_children(topics, stored_graph.children),
        else: %{}

    tree = Topics.Graph.tree(topics, children)

    graph = %{attachment: %{child_id: nil}, topics: topics, tree: tree}
    assign(socket, :variant_data, Map.put(data, :graph, graph))
  end

  defp find_topic(scope, slug) do
    Topic
    |> Ash.Query.filter(slug == ^slug)
    |> Ash.read_one(scope: scope)
  end
end
