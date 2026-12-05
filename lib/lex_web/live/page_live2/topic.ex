defmodule LexWeb.PageLive2.Topic do
  use LexWeb, :html

  require Ash.Query

  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Live.Tagging.Sorting
  alias LexWeb.Router.Path
  alias Utils.Time

  def resource, do: Topic

  def can_edit?(scope, %{topic: topic}), do: scope |> Topic.can_edit_page?(topic)

  def prepare_page(scope, %{topic: topic} = data) do
    if scope |> can_edit?(data),
      do: scope |> Page.description(topic),
      else: {:error, :editing_not_permitted}
  end

  def load(scope, slug) do
    sorting = %{by: :interest, direction: :desc}

    with {:ok, %Topic{} = topic} <- find_topic(scope, slug),
         {:ok, page} <- scope |> Page.description(topic),
         {:ok, members} <- Tagging.present_for_topic(topic, sorting, scope: scope) do
      {:ok,
       %{
         page: page,
         title: topic.name,
         active_section: "topics",
         variant_data: %{topic: topic, members: members, sorting: sorting}
       }}
    end
  end

  def handle_event("sort_members", %{"by" => by}, socket) do
    %{scope: scope, variant_data: data} = socket.assigns

    with {:ok, sorting} <- Sorting.change(data.sorting, by),
         {:ok, members} <- Tagging.present_for_topic(data.topic, sorting, scope: scope) do
      socket = socket |> assign(:variant_data, %{data | members: members, sorting: sorting})

      {:noreply, socket}
    else
      _error -> {:noreply, socket}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  attr :scope, Lex.Scope, required: true

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.topics(@scope)} class="clickable">Topics</.link>
    """
  end

  attr :variant_data, :map, required: true

  def info(assigns) do
    ~H"""
    <p>Created {Time.relative(@variant_data.topic.inserted_at)}</p>
    """
  end

  attr :variant_data, :map, required: true
  slot :editor, required: true

  def body(assigns) do
    ~H"""
    <div class="space-y-4 sm:flex sm:items-start sm:gap-4 sm:space-y-0">
      <div :if={@editor != []} class="description-editor min-w-0 grow">
        {render_slot(@editor)}
      </div>

      <aside :if={@variant_data.members != []} class="space-y-2">
        <h3 class="font-semibold">Members</h3>
        <Components.sort_controls
          alpha_label="Name"
          event="variant:sort_members"
          sorting={@variant_data.sorting}
        />
        <ul class="space-y-1">
          <li :for={group <- @variant_data.members}>{group.tagged_membership.display_name}</li>
        </ul>
      </aside>
    </div>
    """
  end

  defp find_topic(scope, slug) do
    Topic
    |> Ash.Query.filter(slug == ^slug)
    |> Ash.read_one(scope: scope)
  end
end
