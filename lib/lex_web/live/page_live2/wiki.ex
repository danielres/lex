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

  def before_load(socket) do
    socket
    |> subscribe()
    |> Rename.reset()
  end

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

  @impl true
  def handle_event("rename:start", _params, %{assigns: %{live_action: :info}} = socket) do
    %{scope: scope, variant_data: %{page: page}} = socket.assigns
    socket = if can_rename?(scope, page), do: socket |> Rename.start(page), else: socket

    {:noreply, socket}
  end

  @impl true
  def handle_info(notification, socket) do
    %{scope: scope, variant_data: %{page: previous} = data} = socket.assigns

    socket =
      socket
      |> Rename.refresh(previous, notification, "Page", fn socket, page ->
        socket
        |> assign(:variant_data, %{data | page: page})
        |> assign(:page, page)
        |> assign(:title, page.name)
        |> PageLive2.sync_path(Path.prototype(scope, page))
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
    ~H"""
    <Rename.render
      can_rename?={can_rename?(@scope, @variant_data.page)}
      form={@rename.form}
      label="Page name"
      path={Path.prototype(@scope, @variant_data.page)}
    >
      <p>Created {Time.relative(@variant_data.page.inserted_at)}</p>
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
