defmodule LexWeb.PageLive2.Topic do
  use LexWeb, :live_view

  require Ash.Query

  alias Lex.Topics
  alias Lex.Topics.Dimensions
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Live.Tagging.Sorting
  alias LexWeb.PageLive2.Rename
  alias LexWeb.Router.Path
  alias LexWeb.TopicLive.Taggings
  alias LexWeb.TopicsLive.Graph
  alias Utils.Time

  def after_load(socket) do
    if connected?(socket) && socket.assigns[:variant] != __MODULE__ do
      Phoenix.PubSub.subscribe(Lex.PubSub, "topics:topics")
      Phoenix.PubSub.subscribe(Lex.PubSub, "topics:graphs:#{socket.assigns.scope.space.id}")
    end

    reload_graph(socket)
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

  @impl true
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
  attr :resource, Topic, required: true
  attr :scope, Lex.Scope, required: true

  def info(assigns) do
    ~H"""
    <Rename.render form={@form} label="Topic name" resource={@resource} scope={@scope} />
    <p>Created {Time.relative(@resource.inserted_at)}</p>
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
