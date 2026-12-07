defmodule LexWeb.PageLive2.Wiki do
  use LexWeb, :live_view

  alias Lex.Wiki.Page
  alias LexWeb.PageLive2.Rename
  alias LexWeb.Router.Path
  alias Utils.Time

  def after_load(socket), do: socket

  def resource, do: Page

  def load(scope, slug, _local_settings) do
    with {:ok, %Page{} = page} <- scope |> Page.fetch_by_slug(slug) do
      {:ok,
       %{
         page: page,
         title: page.name,
         active_section: "wiki",
         variant_data: %{resource: page}
       }}
    end
  end

  attr :scope, Lex.Scope, required: true

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.wiki(@scope)} class="clickable">Wiki</.link>
    """
  end

  attr :form, Phoenix.HTML.Form, default: nil
  attr :resource, Page, required: true
  attr :scope, Lex.Scope, required: true

  def info(assigns) do
    ~H"""
    <Rename.render form={@form} label="Page name" resource={@resource} scope={@scope} />
    <p>Created {Time.relative(@resource.inserted_at)}</p>
    """
  end

  slot :editor, required: true

  def body(assigns) do
    ~H"""
    {render_slot(@editor)}
    """
  end
end
