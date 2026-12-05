defmodule LexWeb.PageLive2.Member do
  use LexWeb, :html

  alias Lex.Accounts.Membership
  alias Lex.Wiki.Page
  alias LexWeb.Components.Avatar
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
    with {:ok, %Membership{} = member} <-
           Membership.get_active_by_slug(slug, scope: scope, not_found_error?: false),
         {:ok, page} <- scope |> Page.description(member) do
      {:ok,
       %{
         page: page,
         title: member.display_name,
         active_section: "members",
         variant_data: %{member: member}
       }}
    end
  end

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

  attr :variant_data, :map, required: true
  attr :live_action, :atom, required: true
  slot :editor, required: true

  def body(assigns) do
    ~H"""
    <div class="space-y-4">
      <Avatar.render for={@variant_data.member} size="2xl" />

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
