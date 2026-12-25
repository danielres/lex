defmodule LexWeb.TopicsLive.Graph do
  use LexWeb, :live_view
  use LiveDelegate, path: [:graph]

  require Logger

  alias __MODULE__, as: This
  alias Lex.Accounts.Membership
  alias Lex.Items
  alias Lex.Scope
  alias Lex.Topics.Graph
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias Lex.Wiki
  alias LexWeb.Components.IconFor
  alias LexWeb.Router.Path

  delegate(:attachment, This.Attachment)

  def on_mount(params, session, socket) do
    socket
    |> subscribe()
    |> delegate_assign(%{
      children: %{},
      tree: [],
      topics: []
    })
    |> reload_data()
    |> delegate_mount(params, session)
  end

  @impl true
  def handle_event("detach", %{"parent-id" => parent_id, "child-id" => child_id}, socket) do
    case Graph.detach(parent_id, child_id, scope: socket.assigns.scope) do
      {:ok, _graph} ->
        socket =
          socket
          |> reload_data()
          |> Toast.put_toast(:info, "Topic detached")

        {:noreply, socket}

      {:error, reason} ->
        {:noreply, Toast.put_toast(socket, :error, graph_error(reason))}
    end
  end

  defp graph_error(:cycle), do: "That would create a cycle"
  defp graph_error(:invalid_topics), do: "Topics must belong to this space"
  defp graph_error(:self_link), do: "A topic cannot be its own child"
  defp graph_error(_error), do: "Could not update topic graph"

  @impl true
  def handle_info(
        {:topic_counts_changed, space_id},
        %{assigns: %{scope: %{space: %{id: space_id}}}} = socket
      ) do
    {:noreply, reload_data(socket)}
  end

  def handle_info(%{resource: resource, action: %{name: action}}, socket)
      when resource in [Graph, Topic] and action in [:create, :update, :rename, :destroy]
      when resource in [Items.Item, Wiki.Page] and action == :destroy
      when resource == Membership and action in [:accept, :disable] do
    {:noreply, reload_data(socket)}
  end

  def handle_info(_notification, socket), do: {:noreply, socket}

  attr :mode, :atom, values: [:view, :edit, :compact], required: true
  attr :focus_topic_id, :string, required: true
  attr :graph, :map, required: true
  attr :patch?, :boolean, default: false
  attr :scope, Scope, required: true

  @impl true
  def render(assigns) do
    child_id = assigns.graph.attachment.child_id
    focus_topic_id = assigns.focus_topic_id
    topics = assigns.graph.topics
    tree = assigns.graph.tree

    selected_child = topics |> Enum.find(&(&1.id == child_id))
    tree = tree |> Graph.focus(focus_topic_id)

    parent_candidate_ids =
      if selected_child do
        children = assigns.graph.children

        topics
        |> Graph.parent_candidates(children, child_id)
        |> MapSet.new(& &1.id)
      else
        MapSet.new()
      end

    assigns =
      assigns
      |> assign(:parent_candidate_ids, parent_candidate_ids)
      |> assign(:selected_child, selected_child)
      |> assign(:tree, tree)

    ~H"""
    <div
      :if={@selected_child}
      class={[
        "z-50",
        "bg-base-200 p-3 py-2 rounded-box",
        "shadow-lg",
        "border-2 border-info",
        "fixed w-fit right-2 sm:right-8 top-12 leading-tight"
      ]}
    >
      <p class="text-sm">
        Please pick a new parent for <br />
        <span class="font-semibold">{@selected_child.name}</span>
      </p>

      <form
        :if={@graph.attachment.source_parent_id}
        class="mt-4 ml-4"
        phx-change={delegate_event("attachment:mode")}
      >
        <label class="label flex gap-2">
          <input
            type="radio"
            name="parent_mode"
            value="move"
            checked={@graph.attachment.mode == "move"}
          />
          <span>Move</span>
        </label>

        <label class="label flex gap-2">
          <input
            type="radio"
            name="parent_mode"
            value="attach"
            checked={@graph.attachment.mode == "attach"}
          />
          <span>Add</span>
        </label>
      </form>

      <button
        type="button"
        class="btn bg-base-100 hover:bg-info transition btn-sm w-full mt-4"
        phx-click={delegate_event("attachment:cancel")}
      >
        Cancel
      </button>
    </div>

    <div class="space-y-4">
      <p :if={@tree == []} class="text-base-content/60">No topics yet</p>

      <ul
        :if={@tree != []}
        id="topic-graph"
        phx-hook="AutoAnimate"
        class="relative"
      >
        <.topic_node
          :for={node <- @tree}
          scope={@scope}
          attaching?={not is_nil(@selected_child)}
          focus_topic_id={@focus_topic_id}
          node={node}
          parent_candidate_ids={@parent_candidate_ids}
          patch?={@patch?}
          mode={@mode}
        />
      </ul>
    </div>
    """
  end

  attr :attaching?, :boolean, required: true
  attr :mode, :atom, values: [:view, :edit, :compact], required: true
  attr :focus_topic_id, :string, required: true
  attr :node, :map, required: true
  attr :parent_candidate_ids, :any, required: true
  attr :scope, Scope, required: true
  attr :patch?, :boolean, required: true

  def topic_node(assigns) do
    assigns =
      assigns
      |> assign(
        parent_candidate?: MapSet.member?(assigns.parent_candidate_ids, assigns.node.topic.id)
      )

    ~H"""
    <li id={@node.dom_id} phx-hook="AutoAnimate">
      <div
        class={[
          "flex items-center gap-8 transition rounded",
          @mode == :edit && !@attaching? && "hover:bg-base-300/80",
          @attaching? && !@parent_candidate? && "opacity-30"
        ]}
        inert={@attaching? && !@parent_candidate?}
      >
        <button
          :if={@attaching? && @parent_candidate?}
          type="button"
          class={[
            "text-left cursor-pointer",
            "py-0.5 px-2",
            "hover:bg-info rounded"
          ]}
          phx-click={delegate_event("attachment:choose_parent")}
          phx-value-parent-id={@node.topic.id}
          aria-label={"Choose #{@node.topic.name} as parent"}
        >
          {@node.topic.name}
        </button>

        <.link
          :if={!(@attaching? && @parent_candidate?)}
          navigate={if !@patch?, do: Path.to(@scope, @node.topic)}
          patch={if @patch?, do: Path.to(@scope, @node.topic)}
          class={[
            "grow",
            "flex",
            "py-1 px-2",
            "group",
            "leading-tight",
            "clickable"
          ]}
        >
          <span class={[
            @focus_topic_id == @node.topic.id && "font-bold opacity-100"
          ]}>
            {@node.topic.name}
          </span>

          <% show_stats? = @mode == :view && !@attaching? %>
          <.stats
            :if={show_stats?}
            item_count={@node.topic.tagged_item_count}
            page_count={@node.topic.tagged_page_count}
            member_count={@node.topic.tagged_member_count}
          />
        </.link>

        <% show_buttons? = @mode == :edit && !@attaching? %>

        <div
          :if={@mode == :edit}
          id={"#{@node.dom_id}_action_buttons"}
          class={[
            "flex gap-2 transition-opacity",
            show_buttons? && "opacity-100 starting:opacity-0",
            !show_buttons? && "opacity-0"
          ]}
          inert={!show_buttons?}
        >
          <button
            :if={@node.parent_id}
            type="button"
            class="btn btn-circle btn-xs hover:btn-info"
            phx-click={delegate_event("detach")}
            phx-value-parent-id={@node.parent_id}
            phx-value-child-id={@node.topic.id}
            aria-label={"Detach #{@node.topic.name}"}
          >
            <.icon name="hero-link-slash-micro" />
          </button>

          <button
            type="button"
            class="btn btn-circle btn-xs hover:btn-info"
            phx-click="add_children"
            phx-value-parent-id={@node.topic.id}
            aria-label={"Add children under #{@node.topic.name}"}
          >
            <.icon name="hero-plus-micro" />
          </button>

          <button
            type="button"
            class="btn btn-circle btn-xs hover:btn-info"
            phx-click={delegate_event("attachment:start")}
            phx-value-child-id={@node.topic.id}
            phx-value-source-parent-id={@node.parent_id}
            aria-label={"Attach #{@node.topic.name} under another topic"}
          >
            <.icon name="hero-arrow-turn-down-right-micro" />
          </button>
        </div>
      </div>

      <ul
        :if={@node.children != [] || (@attaching? && @parent_candidate?)}
        id={"#{@node.dom_id}-children"}
        aria-hidden={@node.children == []}
        phx-hook="AutoAnimate"
        class={[
          "relative",
          "pl-4 border-l border-base-content/20",
          "ml-2"
        ]}
      >
        <.topic_node
          :for={child <- @node.children}
          mode={@mode}
          focus_topic_id={@focus_topic_id}
          attaching?={@attaching?}
          patch?={@patch?}
          node={child}
          parent_candidate_ids={@parent_candidate_ids}
          scope={@scope}
        />
      </ul>
    </li>
    """
  end

  attr :item_count, :integer, required: true
  attr :page_count, :integer, required: true
  attr :member_count, :integer, required: true

  defp stats(assigns) do
    ~H"""
    <span class={[
      "flex",
      "ml-auto",
      "-mr-5",
      "opacity-80",
      "group-hover:opacity-100",
      "[&_sup]:inline-block",
      "[&_sup]:min-w-6",
      "[&_sup]:text-[10px]",
      "[&_sup]:-ml-0.5",
      "[&_sup]:font-bold",
      "[&_.icon]:size-4",
      "[&_.icon]:transition",
      "[&_.icon]:opacity-50",
      "[&_.icon]:group-hover:opacity-70"
    ]}>
      <.stat target="wiki" count={@page_count} label="tagged pages" testid="topic-pages-count" />
      <.stat
        target="members"
        count={@member_count}
        label="tagged members"
        testid="topic-member-count"
      />
      <.stat target="items" count={@item_count} label="tagged items" testid="topic-items-count" />
    </span>
    """
  end

  attr :target, :string, required: true
  attr :count, :integer, required: true
  attr :label, :string, required: true
  attr :testid, :string, required: true

  defp stat(assigns) do
    ~H"""
    <span>
      <IconFor.render target={@target} />
      <sup data-testid={@testid} class={@count == 0 && "opacity-50"}>{@count}</sup>
      <span class="sr-only">{@label}</span>
    </span>
    """
  end

  defp reload_data(socket) do
    scope = socket.assigns.scope

    # Read the graph first so newly referenced topics cannot be mistaken for dangling IDs.
    graph = Graph |> Ash.read_one!(scope: scope)
    topics = Topic.list_for_graph!(scope)

    children = repair_graph_children(graph, topics, scope)
    tree = Graph.tree(topics, children)

    socket
    |> delegate_assign(:children, children)
    |> delegate_assign(:tree, tree)
    |> delegate_assign(:topics, topics)
  end

  defp repair_graph_children(nil, _topics, _scope), do: %{}

  defp repair_graph_children(graph, topics, scope) do
    case Graph.repair(graph, topics, scope: scope) do
      {:ok, graph} ->
        graph.children

      {:error, error} ->
        Logger.warning("Could not repair topic graph #{graph.id}: #{inspect(error)}")
        Graph.normalize_children(topics, graph.children)
    end
  end

  defp subscribe(socket) do
    if connected?(socket) do
      scope = socket.assigns.scope

      Topic.subscribe(scope)
      Graph.subscribe(scope)
      Tagging.subscribe_topic_counts(scope)
      # Cascaded tagging deletions do not publish individual notifications.
      Items.subscribe(scope.space.id)
      Wiki.subscribe(scope)
      Membership.subscribe_profiles(scope)
    end

    socket
  end
end
