defmodule LexWeb.PageLive.Topic do
  use LexWeb, :live_view
  use LiveDelegate

  require Ash.Query

  alias Lex.Topics
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias LexWeb.Components.ResourceInfo
  alias LexWeb.PageLive.Backlinks
  alias LexWeb.PageLive.Rename
  alias LexWeb.PageLive.Topic.Taggings
  alias LexWeb.Router.Path
  alias LexWeb.TopicsLive.Graph

  delegate(:taggings, Taggings, mount: false, info: false)

  def resource, do: Topic

  def after_load(socket) do
    socket
    |> subscribe_to_graph()
    |> Taggings.after_load()
    |> reload_graph()
  end

  def load(scope, slug, _local_settings) do
    with {:ok, %Topic{} = topic} <- find_topic(scope, slug),
         {:ok, page} <- scope |> Page.description(topic) do
      {:ok,
       %{
         page: page,
         title: topic.name,
         active_section: "topics",
         variant_data: %{resource: topic}
       }}
    else
      {:ok, nil} -> {:redirect, Path.to(scope.space), "Topic not found"}
      {:error, _error} = error -> error
    end
  end

  @impl true
  def handle_info(%{resource: resource, action: %{name: action}}, socket)
      when resource in [Topic, Topics.Graph] and action in [:create, :update, :rename, :destroy],
      do: {:noreply, reload_graph(socket)}

  def handle_info(notification, socket), do: Taggings.handle_info(notification, socket)

  attr :scope, Lex.Scope, required: true

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.topics(@scope)} class="clickable">Topics</.link>
    """
  end

  attr :form, Phoenix.HTML.Form, default: nil
  attr :author, :map, default: nil
  attr :backlinks, :map, required: true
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
    <Backlinks.render :if={!@form} backlinks={@backlinks} scope={@scope} />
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

        <Taggings.render :if={!@editor_only?} scope={@scope} taggings={@variant_data.taggings} />
      </div>

      <aside :if={!@editor_only?} class="min-w-32 max-w-48 text-sm max-md:hidden">
        <Graph.render
          mode={:compact}
          focus_topic_id={@variant_data.resource.id}
          graph={@variant_data.graph}
          patch?
          scope={@scope}
        />
      </aside>
    </div>
    """
  end

  defp subscribe_to_graph(socket) do
    if connected?(socket) && !socket.assigns[:topic_graph_subscribed?] do
      Phoenix.PubSub.subscribe(Lex.PubSub, "topics:graphs:#{socket.assigns.scope.space.id}")
      assign(socket, :topic_graph_subscribed?, true)
    else
      socket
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
