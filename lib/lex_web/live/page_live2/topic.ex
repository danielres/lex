defmodule LexWeb.PageLive2.Topic do
  use LexWeb, :live_view
  use LiveDelegate

  require Ash.Query

  alias Lex.Topics
  alias Lex.Topics.Dimensions
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Live.Tagging.Sorting
  alias LexWeb.PageLive2
  alias LexWeb.PageLive2.Rename
  alias LexWeb.Router.Path
  alias LexWeb.TopicLive.Taggings
  alias LexWeb.TopicsLive.Graph
  alias Utils.Time

  delegate(:rename, Rename, mount: false, info: false)

  def after_load(socket) do
    if connected?(socket) && socket.assigns[:variant] != __MODULE__ do
      Phoenix.PubSub.subscribe(Lex.PubSub, "topics:topics")
      Phoenix.PubSub.subscribe(Lex.PubSub, "topics:graphs:#{socket.assigns.scope.space.id}")
    end

    socket
    |> reload_graph()
    |> Rename.reset()
  end

  def resource, do: Topic

  def load(scope, slug, local_settings) do
    sorting = Sorting.load(scope, local_settings, :topic_taggings)

    with {:ok, %Topic{} = topic} <- find_topic(scope, slug),
         {:ok, page} <- scope |> Page.description(topic),
         {:ok, members} <- Tagging.present_for_topic(topic, sorting, scope: scope) do
      {:ok,
       %{
         page: page,
         title: topic.name,
         active_section: "topics",
         variant_data: %{resource: topic, members: members, sorting: sorting}
       }}
    end
  end

  @impl true
  def handle_event("sort_members", %{"by" => by}, socket) do
    scope = socket.assigns.scope
    data = socket.assigns.variant_data

    with {:ok, sorting} <- Sorting.change(data.sorting, by),
         {:ok, members} <- Tagging.present_for_topic(data.resource, sorting, scope: scope) do
      socket =
        socket
        |> assign(:variant_data, %{data | members: members, sorting: sorting})
        |> Sorting.persist(:topic_taggings, sorting)

      {:noreply, socket}
    else
      _error -> {:noreply, socket}
    end
  end

  def handle_event("rename:start", _params, %{assigns: %{live_action: :info}} = socket) do
    scope = socket.assigns.scope
    topic = socket.assigns.variant_data.resource
    socket = if Ash.can?({topic, :rename}, scope), do: socket |> Rename.start(topic), else: socket

    {:noreply, socket}
  end

  def handle_event("rename:delete", _params, %{assigns: %{live_action: :rename}} = socket) do
    scope = socket.assigns.scope
    topic = socket.assigns.variant_data.resource

    {:noreply, LexWeb.Live.Rename.delete(socket, topic, "topic", Path.topics(scope))}
  end

  @impl true
  def handle_info(
        %{resource: Topic, action: %{name: :destroy}, data: %Topic{id: id, name: name}},
        %{assigns: %{variant_data: %{resource: %Topic{id: id}}, scope: scope}} = socket
      ) do
    socket =
      socket
      |> Toast.put_toast(:info, "Topic #{name} was deleted")
      |> push_navigate(to: Path.topics(scope), replace: true)

    {:noreply, socket}
  end

  def handle_info(%{resource: resource, action: %{name: action}} = notification, socket) do
    data = socket.assigns.variant_data
    previous = data.resource

    socket =
      socket
      |> Rename.refresh(previous, notification, fn socket, topic ->
        socket
        |> assign(:variant_data, %{data | resource: topic})
        |> assign(:title, topic.name)
        |> PageLive2.sync_path(topic)
      end)

    socket =
      if resource in [Topic, Topics.Graph] and action in [:create, :update, :rename, :destroy] do
        reload_graph(socket)
      else
        socket
      end

    {:noreply, socket}
  end

  attr :scope, Lex.Scope, required: true

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.topics(@scope)} class="clickable">Topics</.link>
    """
  end

  attr :resource, Topic, required: true
  attr :scope, Lex.Scope, required: true
  attr :form, Phoenix.HTML.Form, default: nil

  def info(assigns) do
    ~H"""
    <Rename.render
      can_rename?={Ash.can?({@resource, :rename}, @scope)}
      deletable?={Ash.can?({@resource, :destroy}, @scope)}
      form={@form}
      label="Topic name"
      path={Path.prototype(@scope, @resource)}
    >
      <p>Created {Time.relative(@resource.inserted_at)}</p>
    </Rename.render>
    """
  end

  attr :scope, Lex.Scope, required: true
  attr :variant_data, :map, required: true
  slot :editor, required: true

  def body(assigns) do
    taggings = %{
      dimensions: Dimensions.all_for("membership"),
      members: assigns.variant_data.members,
      status: :ready
    }

    editor_only? = assigns.live_action in [:editing, :revisions]

    assigns =
      assigns
      |> assign(taggings: taggings)
      |> assign(:editor_only?, editor_only?)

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
          sorting={@variant_data.sorting}
          taggings={@taggings}
          scope={@scope}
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
        :if={@taggings.members |> length() > 2}
        class="flex justify-end gap-1"
      >
        <Components.sort_controls_dropdown
          alpha_label="Name"
          event="variant:sort_members"
          sorting={@sorting}
          taggings={@taggings.members}
        />
      </div>

      <Taggings.render scope={@scope} taggings={@taggings} />
    </section>
    """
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
