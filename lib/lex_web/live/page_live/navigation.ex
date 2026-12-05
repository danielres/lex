defmodule LexWeb.PageLive.Navigation do
  use LexWeb, :live_view

  alias Ash.Error
  alias Ash.Error.Query.NotFound
  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership.Access
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageName
  alias LexWeb.PageLive.Creation
  alias LexWeb.Live.PageEditor
  alias LexWeb.Live.Rename
  alias LexWeb.PageLive.PageRepository
  alias LexWeb.Router.Path
  alias Utils.Slugify

  @creation_name_flash "page_creation_name"

  def handle_params(socket, %{"page_slug" => slug} = params) do
    scope = socket.assigns.scope
    canonical_slug = slug |> Slugify.generate()

    cond do
      canonical_slug == "" ->
        raise NotFound, resource: Page, primary_key: %{slug: slug}

      canonical_slug != slug ->
        socket |> redirect_to_canonical_slug(scope, params, slug, canonical_slug)

      true ->
        socket |> load_page_from_slug(scope, slug, params)
    end
  end

  def handle_notification(
        socket,
        %Notification{resource: Page, action: %{name: :create}, data: created_page}
      ) do
    host = socket.assigns.host
    space = socket.assigns.scope.space
    creation = socket.assigns.creation

    if host == nil and created_page.space_id == space.id and created_page.slug == creation.slug do
      socket |> load_page(created_page, nil)
    else
      socket
    end
  end

  def handle_notification(
        socket,
        %Notification{resource: Page, action: %{name: :rename}, data: renamed_page}
      ) do
    %{host: previous, live_action: live_action, scope: scope, page_repository: repository} =
      socket.assigns

    with true <- renamed_page.space_id == scope.space.id,
         %Page{id: id} <- previous,
         true <- id == renamed_page.id,
         %Page{} = page <- Enum.find(repository.pages, &(&1.id == id)),
         true <- previous.name != page.name or previous.slug != page.slug do
      number = socket.assigns.revisions.requested_number

      path =
        case live_action do
          :editing -> nil
          :revisions when is_nil(number) -> Path.revisions(scope, page)
          :revisions -> Path.to(scope, page, number)
          _ -> Path.to(scope, page)
        end

      socket
      |> assign(:host, page)
      |> assign(:page, page)
      |> Rename.apply_change(previous, page, "Page", path)
    else
      _other -> socket
    end
  end

  def handle_notification(socket, %Notification{
        resource: Page,
        action: %{name: :destroy},
        data: page
      }) do
    %{host: current_page, scope: scope} = socket.assigns

    if current_page && current_page.id == page.id do
      socket
      |> Toast.put_toast(:info, "Page #{page.name} was deleted")
      |> push_navigate(to: Path.wiki(scope), replace: true)
    else
      socket
    end
  end

  def handle_notification(socket, _notification), do: socket

  defp load_page(socket, page, revision_number) do
    socket
    |> assign(:host, page)
    |> assign(:page, page)
    |> Rename.clear()
    |> PageEditor.Revisions.reload(revision_number)
    |> PageRepository.reload()
  end

  defp redirect_to_canonical_slug(socket, scope, params, slug, canonical_slug) do
    path =
      case socket.assigns.live_action do
        :revisions ->
          page =
            scope
            |> Page.fetch_by_slug(canonical_slug)
            |> case do
              {:ok, %Page{} = page} -> page
              {:ok, nil} -> raise NotFound, resource: Page, primary_key: %{slug: canonical_slug}
              {:error, error} -> raise error
            end

          number = params["revision_number"]
          if number, do: Path.to(scope, page, number), else: Path.revisions(scope, page)

        _live_action ->
          scope |> Path.wiki(canonical_slug)
      end

    socket =
      case PageName.normalize(slug) do
        {:ok, name} -> socket |> put_flash(@creation_name_flash, name)
        {:error, _message} -> socket
      end

    socket = socket |> push_patch(to: path)

    {:noreply, socket}
  end

  defp load_page_from_slug(socket, scope, slug, params) do
    live_action = socket.assigns.live_action
    suggested_name = socket.assigns.flash |> Phoenix.Flash.get(@creation_name_flash)

    socket =
      if connected?(socket) do
        socket |> clear_flash(@creation_name_flash)
      else
        socket
      end

    scope
    |> Page.fetch_by_slug(slug)
    |> case do
      {:ok, nil} when live_action == :revisions ->
        raise NotFound, resource: Page, primary_key: %{slug: slug}

      {:ok, nil} when slug == "home" ->
        socket =
          socket
          |> load_home_or_creation(scope, slug, suggested_name, params["revision_number"])

        {:noreply, socket}

      {:ok, nil} ->
        socket = socket |> load_creation(scope, slug, suggested_name)

        {:noreply, socket}

      {:ok, page} ->
        socket = socket |> load_page(page, params["revision_number"])

        {:noreply, socket}

      {:error, %Error.Invalid{}} ->
        raise NotFound, resource: Page, primary_key: %{slug: slug}

      {:error, error} ->
        raise error
    end
  end

  defp load_home_or_creation(socket, scope, slug, suggested_name, revision_number) do
    if scope |> Access.can?(:edit_pages) do
      page = scope |> Page.ensure!("Home")

      socket |> load_page(page, revision_number)
    else
      socket |> load_creation(scope, slug, suggested_name)
    end
  end

  defp load_creation(socket, scope, slug, suggested_name) do
    socket
    |> assign(:host, nil)
    |> assign(:page, nil)
    |> Rename.clear()
    |> Creation.reload(scope, slug, suggested_name)
  end
end
