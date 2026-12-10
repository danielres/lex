defmodule LexWeb.WikiLive.LinkGraph do
  @moduledoc false

  use LexWeb, :live_view
  use LiveDelegate, path: [:link_graph]

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageLink
  alias LexWeb.PageReference

  def on_mount(_params, _session, socket) do
    if connected?(socket) do
      Phoenix.PubSub.subscribe(Lex.PubSub, "topics:topics")
      Membership.subscribe_profiles(socket.assigns.scope)
    end

    delegate_assign(socket, %{graph: nil, refresh_pending?: false})
  end

  def load(socket) do
    case build(socket.assigns.scope, socket.assigns.pages) do
      {:ok, graph} -> delegate_assign(socket, :graph, graph)
      {:error, _error} -> socket
    end
  end

  def handle_notification(
        %{
          assigns: %{
            view: :graph,
            link_graph: %{refresh_pending?: false},
            scope: %{space: %{id: space_id}}
          }
        } = socket,
        %Notification{resource: resource, action: %{name: action}, data: %{space_id: space_id}}
      )
      when resource == Page and action in [:create, :rename, :destroy]
      when resource == PageLink and action in [:create, :destroy]
      when resource == Topic and action in [:rename, :destroy]
      when resource == Membership and action in [:accept, :disable] do
    Process.send_after(self(), {:link_graph, :refresh}, 60)
    delegate_assign(socket, :refresh_pending?, true)
  end

  def handle_notification(socket, _notification), do: socket

  @impl true
  def handle_info(:refresh, socket) do
    socket = delegate_assign(socket, :refresh_pending?, false)
    socket = if socket.assigns.view == :graph, do: load(socket), else: socket
    {:noreply, socket}
  end

  @impl true
  def handle_event("open", %{"id" => id}, socket) do
    case socket.assigns do
      %{view: :graph, link_graph: %{graph: %{nodes: %{^id => %{path: path}}}}} ->
        {:noreply, push_navigate(socket, to: path)}

      _assigns ->
        {:noreply, socket}
    end
  end

  attr :graph, :map, default: nil

  @impl true
  def render(assigns) do
    ~H"""
    <div data-testid="wiki-link-graph" class="bg-base-100/30 dark:bg-base-300/30 rounded-box">
      <p :if={is_nil(@graph)} role="status">Could not load the link graph.</p>
      <p :if={@graph && @graph.nodes == %{}} class="text-base-content/60">No pages to show.</p>
      <div
        :if={@graph && @graph.nodes != %{}}
        id="wiki-link-graph"
        phx-hook="WikiLinkGraph"
        data-graph={Jason.encode!(@graph)}
        data-open-event={delegate_event("open")}
        class={[
          "[--wiki:#2563eb] [--topic:#7e22ce] [--member:#047857] [--graph-label:#334155]",
          "dark:[--wiki:#60a5fa] dark:[--topic:#c084fc] dark:[--member:#34d399] dark:[--graph-label:#e2e8f0]"
        ]}
      >
        <div class="flex flex-wrap gap-3 text-sm px-4 pt-2">
          <span class="text-[var(--wiki)]">● Wiki</span>
          <span class="text-[var(--topic)]">● Topic</span>
          <span class="text-[var(--member)]">● Member</span>
        </div>
        <div id="wiki-link-graph-renderer" phx-update="ignore">
          <div data-graph-canvas class="h-[65vh] min-h-72 w-full" aria-label="Wiki link graph"></div>
          <p data-graph-error hidden role="status">The graph is unavailable in this browser.</p>
        </div>
      </div>
    </div>
    """
  end

  defp build(scope, pages) do
    with {:ok, page_links} <- PageLink.outgoing(scope) do
      home = Enum.find(pages, &(&1.slug == "home"))
      nodes = if home, do: %{home.id => PageReference.from_page(scope, home)}, else: %{}

      {nodes, edges} =
        Enum.reduce(page_links, {nodes, []}, fn page_link, graph ->
          add_link(scope, page_link, graph)
        end)

      {:ok, %{home_id: home && home.id, nodes: nodes, edges: Enum.sort(edges)}}
    end
  end

  defp add_link(scope, page_link, {nodes, edges} = graph) do
    with %{id: source_id} = source <- reference(scope, page_link.source_page),
         %{id: target_id} = target <- reference(scope, page_link.target_page) do
      nodes = nodes |> Map.put(source_id, source) |> Map.put(target_id, target)
      {nodes, [[source_id, target_id] | edges]}
    else
      nil -> graph
    end
  end

  defp reference(scope, %Page{} = page), do: PageReference.from_page(scope, page)
  defp reference(_scope, _page), do: nil
end
