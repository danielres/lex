defmodule LexWeb.PageLive2.Wiki do
  use LexWeb, :live_view
  use LiveDelegate

  alias Lex.Wiki
  alias Lex.Wiki.Page
  alias LexWeb.PageLive2
  alias LexWeb.PageLive2.Rename
  alias LexWeb.Router.Path
  alias Utils.Time

  delegate(:rename, Rename, mount: false, info: false)

  def after_load(socket) do
    socket
    |> subscribe()
    |> Rename.reset()
  end

  def resource, do: Page

  def can_edit?(scope, %{resource: page}), do: scope |> Page.can_edit_page?(page)

  def load(scope, slug) do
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

  @impl true
  def handle_event("rename:start", _params, %{assigns: %{live_action: :info}} = socket) do
    scope = socket.assigns.scope
    page = socket.assigns.variant_data.resource
    socket = if can_rename?(scope, page), do: socket |> Rename.start(page), else: socket

    {:noreply, socket}
  end

  @impl true
  def handle_info(notification, socket) do
    data = socket.assigns.variant_data
    previous = data.resource

    socket =
      socket
      |> Rename.refresh(previous, notification, "Page", fn socket, page ->
        socket
        |> assign(:variant_data, %{data | resource: page})
        |> assign(:page, page)
        |> assign(:title, page.name)
        |> PageLive2.sync_path(page)
      end)

    {:noreply, socket}
  end

  attr :scope, Lex.Scope, required: true

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.wiki(@scope)} class="clickable">Wiki</.link>
    """
  end

  attr :variant_data, :map, required: true
  attr :scope, Lex.Scope, required: true
  attr :rename, :map, required: true

  def info(assigns) do
    assigns = assigns |> assign(:page, assigns.variant_data.resource)

    ~H"""
    <Rename.render
      can_rename?={can_rename?(@scope, @page)}
      form={@rename.form}
      label="Page name"
      path={Path.prototype(@scope, @page)}
    >
      <p>Created {Time.relative(@page.inserted_at)}</p>
    </Rename.render>
    """
  end

  slot :editor, required: true

  def body(assigns) do
    ~H"""
    {render_slot(@editor)}
    """
  end

  defp subscribe(socket) do
    if connected?(socket) && socket.assigns[:variant] != __MODULE__, do: Wiki.subscribe()

    socket
  end

  defp can_rename?(scope, page), do: page.slug != "home" && Ash.can?({page, :rename}, scope)
end
