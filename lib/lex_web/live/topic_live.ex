defmodule LexWeb.TopicLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Lex.Topics
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias LexWeb.Layouts
  alias LexWeb.Live.PageEditor
  alias LexWeb.Live.Rename
  alias LexWeb.PageLive.PageRepository
  alias LexWeb.Router.Path
  alias LexWeb.TopicLive.Info
  alias LexWeb.TopicLive.Taggings
  alias LexWeb.TopicsLive.Graph
  alias LexWeb.UI

  delegate(:rename, Rename, info: false)
  delegate(:graph, Graph)
  delegate(:info, Info, info: false, mount: false)
  delegate(:taggings, Taggings)
  delegate(:revisions, PageEditor.Revisions, info: false)
  delegate(:ui, UI)
  delegate(:editing, PageEditor.Editing, info: false)
  delegate(:page_repository, PageRepository, info: false)

  require Ash.Query

  @impl true
  def mount(params, session, socket) do
    if connected?(socket), do: Lex.Wiki.subscribe()

    socket =
      socket
      |> delegate_mount(params, session)
      |> PageEditor.configure(:topic, &prepare_description/1, &return_to_topic/1)

    {:ok, socket}
  end

  @impl true
  def handle_params(%{"topic_slug" => slug} = params, _uri, socket) do
    scope = socket.assigns.scope

    case find_topic(scope, slug) do
      {:ok, topic} ->
        live_action = socket.assigns[:action_after_slug_patch] || socket.assigns.live_action

        socket =
          socket
          |> assign(:topic, topic)
          |> assign(:routed_slug, slug)
          |> assign(:live_action, live_action)
          |> assign(:action_after_slug_patch, nil)
          |> Rename.clear()
          |> Taggings.load_topic()
          |> PageEditor.load_description(topic)
          |> PageEditor.load_revisions(params["revision_number"])
          |> PageRepository.reload()

        {:noreply, socket}

      {:error, _error} ->
        {:noreply,
         socket
         |> Toast.put_toast(:error, "Topic not found")
         |> push_navigate(to: Path.to(scope.space))}
    end
  end

  @impl true
  def handle_info(%{resource: Topics.Graph} = msg, socket) do
    Graph.handle_info(msg, socket)
  end

  @impl true
  def handle_info(
        %{resource: Topic, action: %{name: :rename}, data: %Topic{id: id}} = message,
        %{assigns: %{topic: %Topic{id: id} = previous, scope: scope}} = socket
      ) do
    {:noreply, socket} = Graph.handle_info(message, socket)

    case Ash.get(Topic, id, load: [:author], scope: scope) do
      {:ok, topic} when topic.name != previous.name or topic.slug != previous.slug ->
        path =
          if socket.assigns.live_action != :editing do
            PageEditor.host_path(socket, topic)
          end

        socket =
          socket
          |> assign(:topic, topic)
          |> Rename.apply_change(previous, topic, "Topic", path)

        {:noreply, socket}

      _result ->
        {:noreply, socket}
    end
  end

  def handle_info(
        %{resource: Topic, action: %{name: :destroy}, data: %Topic{id: id, name: name}},
        %{assigns: %{topic: %Topic{id: id}, scope: scope}} = socket
      ) do
    socket =
      socket
      |> Toast.put_toast(:info, "Topic #{name} was deleted")
      |> push_navigate(to: Path.topics(scope), replace: true)

    {:noreply, socket}
  end

  @impl true
  def handle_info(%{resource: Topic} = msg, socket) do
    Graph.handle_info(msg, socket)
  end

  @impl true
  def handle_info(%{resource: Tagging} = msg, socket) do
    Taggings.handle_info(msg, socket)
  end

  @impl true
  def handle_info(%Ash.Notifier.Notification{resource: resource} = notification, socket)
      when resource in [Lex.Wiki.Page, Lex.Wiki.PageDocument] do
    topic = socket.assigns.topic

    socket =
      socket
      |> PageRepository.refresh(notification)
      |> PageEditor.refresh_description(topic, notification)

    {:noreply, socket}
  end

  def handle_info(
        %Ash.Notifier.Notification{
          resource: Lex.Wiki.PageRevision,
          action: %{name: :create},
          data: revision
        },
        socket
      ) do
    socket = socket |> PageEditor.page_saved(revision, "Topic description saved")

    {:noreply, socket}
  end

  @impl true
  def handle_event("toggle_sort_taggings", _params, socket) do
    live_action =
      case socket.assigns.live_action do
        :sort_taggings -> :show
        _ -> :sort_taggings
      end

    socket =
      socket
      |> PageEditor.transition(fn socket ->
        socket
        |> Rename.clear()
        |> assign(:live_action, live_action)
        |> sync_slug()
      end)

    {:noreply, socket}
  end

  @impl true
  def handle_event(
        "rename:open",
        _params,
        %{assigns: %{live_action: :info, topic: %Topic{} = topic, scope: scope}} = socket
      ) do
    if Ash.can?({topic, :rename}, scope) do
      {:noreply, Rename.open(socket, topic)}
    else
      {:noreply, socket}
    end
  end

  def handle_event(
        "rename:delete",
        _params,
        %{assigns: %{live_action: :rename, topic: topic, scope: scope}} = socket
      ) do
    {:noreply, Rename.delete(socket, topic, "topic", Path.topics(scope))}
  end

  def handle_event("close_dialog", _params, socket) do
    {:noreply, socket |> Rename.clear() |> assign(:live_action, :show)}
  end

  @impl true
  def render(assigns) do
    show_extras? = assigns.live_action not in [:editing, :revisions]
    can_edit? = Topic.can_edit_page?(assigns.scope, assigns.topic)

    assigns =
      assigns
      |> assign(:can_edit?, can_edit?)
      |> assign(:show_extras?, show_extras?)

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
          collapse?={@live_action == :editing}
          toolbar?={@live_action == :editing}
          close_event={@live_action in [:info, :rename, :sort_taggings] && "close_dialog"}
          dialog?={@live_action not in [:show, :editing]}
        >
          <:crumb>
            <.link navigate={Path.topics(@scope)} class="opacity-80 hover:opacity-100 transition">Topics</.link>
          </:crumb>

          <:title>
            {@topic.name}

            <span class="ml-2">
              <Rename.button_edit
                :if={@live_action == :info && Ash.can?({@topic, :rename}, @scope)}
                label="Edit topic name"
              />
            </span>
          </:title>

          <:actions>
            <.action_buttons
              can_edit?={@can_edit?}
              editing={@editing}
              live_action={@live_action}
            />
          </:actions>

          <:dialog>
            <div :if={@live_action == :rename} class="pt-4">
              <Rename.render_form
                form={@rename.form}
                label="Topic name"
                path_prefix="/topics/"
                deletable?={Ash.can?({@topic, :destroy}, @scope)}
              />
            </div>
            <Info.render :if={@live_action == :info} topic={@topic} scope={@scope} info={@info} />
            <Taggings.render_sorting :if={@live_action == :sort_taggings} taggings={@taggings} />
            <PageEditor.versions_dialog
              :if={@live_action == :revisions}
              can_edit?={@can_edit?}
              host={@topic}
              revisions={@revisions}
              scope={@scope}
            />
          </:dialog>

          <:toolbar>
            <PageEditor.toolbar_target :if={@page} page={@page} />
          </:toolbar>
        </Layouts.page_head>
      </:page_head>

      <div class="sm:flex gap-3" inert={@live_action == :sort_taggings}>
        <div class="space-y-4 min-w-0 grow">
          <PageEditor.content
            :if={@page && (@live_action in [:editing, :revisions] || @has_description?)}
            can_edit?={@can_edit?}
            saving?={@editing.saving?}
            live_action={@live_action}
            page={@page}
            page_repository={@page_repository}
            revisions={@revisions}
            scope={@scope}
          />

          <Taggings.render :if={@show_extras?} scope={@scope} taggings={@taggings} />
          <%!-- <p>Added: {Utils.Time.relative(@topic.inserted_at)}</p> --%>
        </div>

        <hr
          :if={@show_extras? && (@taggings.members |> length() > 0 || @has_description?)}
          class="my-6 sm:hidden border-base-content/20 border-t-2"
        />

        <aside :if={@show_extras?} class="text-sm min-w-42">
          <Graph.render
            edit?={false}
            focus_topic_id={@topic.id}
            graph={@graph}
            patch?
            scope={@scope}
          />
        </aside>
      </div>
    </Layouts.app>
    """
  end

  defp find_topic(scope, slug) do
    Topic
    |> Ash.Query.filter(slug == ^slug)
    |> Ash.Query.load(:author)
    |> Ash.read_one(not_found_error?: true, scope: scope)
  end

  attr :can_edit?, :boolean, required: true
  attr :editing, :map, required: true
  attr :live_action, :atom, required: true

  defp action_buttons(assigns) do
    ~H"""
    <Layouts.action_button
      active?={@live_action == :sort_taggings}
      icon="hero-arrows-up-down"
      phx-click="toggle_sort_taggings"
      title="Sort"
    />

    <Info.button_toggle active?={@live_action == :info || @live_action == :rename} />

    <PageEditor.versions_button active?={@live_action == :revisions} />

    <PageEditor.edit_button
      :if={@can_edit?}
      active?={@live_action == :editing}
      saving?={@editing.saving?}
    />
    """
  end

  def sync_slug(socket) do
    %{live_action: live_action, routed_slug: slug, scope: scope, topic: topic} = socket.assigns

    if topic.slug == slug do
      socket
    else
      socket
      |> assign(:action_after_slug_patch, live_action)
      |> push_patch(to: Path.to(scope, topic), replace: true)
    end
  end

  defp return_to_topic(%{assigns: %{scope: scope, topic: topic}} = socket) do
    socket |> push_patch(to: Path.to(scope, topic), replace: true)
  end

  defp prepare_description(%{assigns: %{scope: scope, topic: topic}}) do
    with {:ok, current} <- Ash.get(Topic, topic.id, scope: scope) do
      scope |> Lex.Wiki.Page.ensure_description(current)
    end
  end
end
