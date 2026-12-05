defmodule LexWeb.PageLive2.Member do
  use LexWeb, :html

  alias Lex.Accounts.Membership
  alias Lex.Topics
  alias Lex.Wiki.Page
  alias LexWeb.Components.Avatar
  alias LexWeb.Live.Tagging
  alias LexWeb.Router.Path
  alias Utils.Time

  def resource, do: Membership

  def can_edit?(scope, %{member: member}), do: scope |> Membership.can_edit_page?(member)

  def prepare_page(scope, %{member: member} = data) do
    if scope |> can_edit?(data),
      do: scope |> Page.description(member),
      else: {:error, :editing_not_permitted}
  end

  def load(scope, slug) do
    sorting = %{by: :interest, direction: :desc}

    with {:ok, %Membership{} = member} <-
           Membership.get_active_by_slug(slug, scope: scope, not_found_error?: false),
         {:ok, page} <- scope |> Page.description(member),
         {:ok, taggings} <- scope |> Topics.Tagging.profile(member, sorting) do
      {:ok,
       %{
         page: page,
         title: member.display_name,
         active_section: "members",
         variant_data: %{member: member, sorting: sorting, taggings: taggings}
       }}
    end
  end

  def handle_event("sort_topics", %{"by" => by}, socket) do
    %{scope: scope, variant_data: data} = socket.assigns

    with {:ok, sorting} <- Tagging.Sorting.change(data.sorting, by),
         {:ok, taggings} <- scope |> Topics.Tagging.profile(data.member, sorting) do
      socket = socket |> assign(:variant_data, %{data | sorting: sorting, taggings: taggings})

      {:noreply, socket}
    else
      _error -> {:noreply, socket}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  attr :scope, Lex.Scope, required: true

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.members(@scope)} class="clickable">Members</.link>
    """
  end

  attr :variant_data, :map, required: true

  def info(assigns) do
    ~H"""
    <div>Member for: {Time.relative(@variant_data.member.inserted_at)}</div>
    """
  end

  attr :live_action, :atom, required: true
  attr :scope, Lex.Scope, required: true
  attr :variant_data, :map, required: true
  slot :editor, required: true

  def body(assigns) do
    ~H"""
    <div class="space-y-4">
      <Avatar.render for={@variant_data.member} size="2xl" />

      <section
        :if={@live_action not in [:editing, :revisions] and @variant_data.taggings.groups != []}
        class="space-y-2"
      >
        <Tagging.Components.sort_controls
          alpha_label="Topic name"
          event="variant:sort_topics"
          sorting={@variant_data.sorting}
        />
        <Tagging.ProfileTaggings.render scope={@scope} taggings={@variant_data.taggings} />
      </section>

      <div
        :if={@editor != []}
        class={[
          "description-editor",
          @live_action not in [:editing, :revisions] && "max-h-64 overflow-y-auto"
        ]}
      >
        {render_slot(@editor)}
      </div>
    </div>
    """
  end
end
