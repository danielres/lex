defmodule LexWeb.TopicsLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Lex.Topics
  alias LexWeb.Layouts
  alias LexWeb.TopicsLive.Creation
  alias LexWeb.TopicsLive.Graph
  alias LexWeb.UI

  delegate(:creation, Creation)
  delegate(:graph, Graph)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    socket =
      socket
      |> assign(live_action: :view)
      |> delegate_mount(params, session)

    {:ok, socket}
  end

  @impl true
  def handle_info(%{resource: Topics.Graph} = msg, socket) do
    Graph.handle_info(msg, socket)
  end

  @impl true
  def handle_info(%{resource: Topics.Topic} = msg, socket) do
    Graph.handle_info(msg, socket)
  end

  def handle_event("toggle_live_action:creation", _params, socket) do
    live_action = if socket.assigns.live_action == :creation, do: :view, else: :creation
    socket = socket |> assign(live_action: live_action)
    {:noreply, socket}
  end

  def handle_event("toggle_live_action:edit", _params, socket) do
    live_action = if socket.assigns.live_action == :edit, do: :view, else: :edit
    socket = socket |> assign(live_action: live_action)
    {:noreply, socket}
  end

  def handle_event("live_action:reset", _params, socket) do
    socket = socket |> assign(live_action: :view)
    {:noreply, socket}
  end

  def handle_event("add_children", %{"parent-id" => parent_id}, socket) do
    socket =
      socket
      |> Creation.select_parent(parent_id)
      |> assign(:live_action, :creation)

    {:noreply, socket}
  end

  defp dialog?(live_action), do: live_action == :creation

  @impl true
  def render(assigns) do
    focus_topic_id =
      if assigns.live_action == :creation do
        parent_form = assigns.creation.parent_form
        parent_form |> Phoenix.HTML.Form.input_value(:parent_id)
      end

    assigns = assigns |> assign(focus_topic_id: focus_topic_id)

    ~H"""
    <Layouts.app
      active="topics"
      flash={@flash}
      scope={@scope}
      socket={@socket}
      ui={@ui}
    >
      <:page_head>
        <Layouts.page_head
          close_event={@live_action != :view && "live_action:reset"}
          dialog?={dialog?(@live_action)}
        >
          <:crumb><span class="opacity-80">Topics</span></:crumb>
          <:title>Overview</:title>
          <:actions><.action_buttons live_action={@live_action} /></:actions>
          <:dialog :if={dialog?(@live_action)}>
            <Creation.render_form creation={@creation} topics={@graph.topics} />
          </:dialog>
        </Layouts.page_head>
      </:page_head>

      <div inert={dialog?(@live_action)} class="sm:-ml-1">
        <Graph.render
          edit?={@live_action == :edit}
          focus_topic_id={@focus_topic_id}
          graph={@graph}
          scope={@scope}
        />
      </div>
    </Layouts.app>
    """
  end

  attr :live_action, :atom, required: true

  def action_buttons(assigns) do
    ~H"""
    <Layouts.action_button
      active?={@live_action == :creation}
      icon="hero-plus-micro"
      phx-click="toggle_live_action:creation"
      title="Add topic"
    />

    <Layouts.action_button
      active?={@live_action == :edit}
      icon="hero-pencil-micro"
      phx-click="toggle_live_action:edit"
      title="Edit topic"
    />
    """
  end
end
