defmodule LexWeb.PageLive2.Wiki do
  use LexWeb, :html

  alias Lex.Wiki.Page
  alias LexWeb.Router.Path
  alias Utils.Time

  def resource, do: Page

  def can_edit?(scope, %{page: page}), do: scope |> Page.can_edit_page?(page)

  def prepare_page(scope, %{page: page} = data) do
    if scope |> can_edit?(data), do: {:ok, page}, else: {:error, :editing_not_permitted}
  end

  def load(scope, slug) do
    with {:ok, %Page{} = page} <- scope |> Page.fetch_by_slug(slug) do
      {:ok,
       %{
         page: page,
         title: page.name,
         active_section: "wiki",
         variant_data: %{page: page}
       }}
    end
  end

  attr :scope, Lex.Scope, required: true

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.wiki(@scope)} class="clickable">Wiki</.link>
    """
  end

  attr :variant_data, :map, required: true

  def info(assigns) do
    ~H"""
    <p>Created {Time.relative(@variant_data.page.inserted_at)}</p>
    """
  end

  slot :editor, required: true

  def body(assigns) do
    ~H"""
    {render_slot(@editor)}
    """
  end
end
