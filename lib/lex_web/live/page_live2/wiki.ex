defmodule LexWeb.PageLive2.Wiki do
  use LexWeb, :live_view
  use LiveDelegate

  alias Lex.Wiki.Page
  alias LexWeb.PageLive2
  alias LexWeb.PageLive2.Rename
  alias LexWeb.Router.Path
  alias Utils.Time

  delegate(:rename, Rename, mount: false, info: false)

  def after_load(socket), do: socket |> Rename.reset()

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

  @impl true
  def handle_event("rename:start", _params, %{assigns: %{live_action: :info}} = socket) do
    scope = socket.assigns.scope
    page = socket.assigns.variant_data.resource
    socket = if can_rename?(scope, page), do: socket |> Rename.start(page), else: socket

    {:noreply, socket}
  end

  def handle_event("rename:delete", _params, %{assigns: %{live_action: :rename}} = socket) do
    scope = socket.assigns.scope
    page = socket.assigns.variant_data.resource

    {:noreply, LexWeb.Live.Rename.delete(socket, page, "page", Path.wiki(scope))}
  end

  @impl true
  def handle_info(
        %{resource: Page, action: %{name: :destroy}, data: %Page{id: id, name: name}},
        %{assigns: %{variant_data: %{resource: %Page{id: id}}, scope: scope}} = socket
      ) do
    socket =
      socket
      |> Toast.put_toast(:info, "Page #{name} was deleted")
      |> push_navigate(to: Path.wiki(scope), replace: true)

    {:noreply, socket}
  end

  def handle_info(notification, socket) do
    data = socket.assigns.variant_data
    previous = data.resource

    socket =
      socket
      |> Rename.refresh(previous, notification, fn socket, page ->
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

  attr :resource, Page, required: true
  attr :scope, Lex.Scope, required: true
  attr :form, Phoenix.HTML.Form, default: nil

  def info(assigns) do
    ~H"""
    <Rename.render
      can_rename?={can_rename?(@scope, @resource)}
      deletable?={Ash.can?({@resource, :destroy}, @scope)}
      form={@form}
      label="Page name"
      path={Path.prototype(@scope, @resource)}
    >
      <p>Created {Time.relative(@resource.inserted_at)}</p>
    </Rename.render>
    """
  end

  slot :editor, required: true

  def body(assigns) do
    ~H"""
    {render_slot(@editor)}
    """
  end

  defp can_rename?(scope, page), do: page.slug != "home" && Ash.can?({page, :rename}, scope)
end
