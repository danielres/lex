defmodule LexWeb.PageLive2.Topic do
  use LexWeb, :live_view
  use LiveDelegate

  require Ash.Query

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
  alias Utils.Time

  delegate(:rename, Rename, mount: false, info: false)

  def after_load(socket) do
    socket
    |> subscribe()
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

  @impl true
  def handle_info(notification, socket) do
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

    {:noreply, socket}
  end

  attr :scope, Lex.Scope, required: true

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.topics(@scope)} class="clickable">Topics</.link>
    """
  end

  attr :variant_data, :map, required: true
  attr :scope, Lex.Scope, required: true
  attr :rename, :map, required: true

  def info(assigns) do
    assigns = assigns |> assign(:topic, assigns.variant_data.resource)

    ~H"""
    <Rename.render
      can_rename?={Ash.can?({@topic, :rename}, @scope)}
      form={@rename.form}
      label="Topic name"
      path={Path.prototype(@scope, @topic)}
    >
      <p>Created {Time.relative(@topic.inserted_at)}</p>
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

    assigns = assigns |> assign(:taggings, taggings)

    ~H"""
    <div class="space-y-4 sm:flex sm:items-start sm:gap-4 sm:space-y-0">
      <div :if={@editor != []} class="description-editor min-w-0 grow">
        {render_slot(@editor)}
      </div>

      <aside :if={@taggings.members != []} class="space-y-2 sm:basis-2/5 sm:min-w-0">
        <h3 class="font-semibold">Members</h3>
        <Components.sort_controls
          alpha_label="Name"
          event="variant:sort_members"
          sorting={@variant_data.sorting}
        />
        <Taggings.render scope={@scope} taggings={@taggings} />
      </aside>
    </div>
    """
  end

  defp subscribe(socket) do
    if connected?(socket) && socket.assigns[:variant] != __MODULE__ do
      Phoenix.PubSub.subscribe(Lex.PubSub, "topics:topics")
    end

    socket
  end

  defp find_topic(scope, slug) do
    Topic
    |> Ash.Query.filter(slug == ^slug)
    |> Ash.read_one(scope: scope)
  end
end
