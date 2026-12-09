defmodule LexWeb.PageLive.Wiki do
  use LexWeb, :live_view

  alias Ash.Error.Query.NotFound
  alias Ash.Notifier.Notification
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageName
  alias Lex.Wiki.PageSlug
  alias LexWeb.Components.ResourceInfo
  alias LexWeb.PageLive.Backlinks
  alias LexWeb.PageLive.Rename
  alias LexWeb.Router.Path
  alias Utils.Slugify

  @creation_name_flash "page_creation_name"

  def resource, do: Page

  def after_load(
        %{
          assigns: %{
            live_action: :show,
            variant_data: %{resource: nil, slug: "home", creation_form: form}
          }
        } =
          socket
      )
      when not is_nil(form) do
    page = Page.ensure!(socket.assigns.scope, "Home")
    assign(socket, page_data(page))
  end

  def after_load(
        %{assigns: %{variant_data: %{creation_form: %Phoenix.HTML.Form{}} = data}} = socket
      ) do
    case Phoenix.Flash.get(socket.assigns.flash, @creation_name_flash) do
      nil ->
        socket

      name ->
        form = creation_form(socket.assigns.scope, name)
        socket = assign(socket, :variant_data, %{data | creation_form: form})
        if connected?(socket), do: clear_flash(socket, @creation_name_flash), else: socket
    end
  end

  def after_load(socket), do: socket

  def canonicalize(socket, slug, revision) do
    canonical_slug = Slugify.generate(slug)
    scope = socket.assigns.scope

    case canonical_slug do
      "" ->
        raise NotFound, resource: Page, primary_key: %{slug: slug}

      ^slug ->
        :canonical

      canonical_slug when socket.assigns.live_action == :revisions ->
        page =
          case Page.fetch_by_slug(scope, canonical_slug) do
            {:ok, %Page{} = page} -> page
            {:ok, nil} -> raise NotFound, resource: Page, primary_key: %{slug: canonical_slug}
            {:error, error} -> raise error
          end

        path = if revision, do: Path.to(scope, page, revision), else: Path.revisions(scope, page)
        {:noreply, push_patch(socket, to: path, replace: true)}

      canonical_slug ->
        socket =
          case PageName.normalize(slug) do
            {:ok, name} -> put_flash(socket, @creation_name_flash, name)
            {:error, _error} -> socket
          end

        {:noreply, push_patch(socket, to: Path.wiki(scope, canonical_slug), replace: true)}
    end
  end

  def load(scope, slug, _local_settings) do
    if PageSlug.valid?(slug) do
      case Page.fetch_by_slug(scope, slug) do
        {:ok, %Page{} = page} ->
          {:ok, page_data(page)}

        {:ok, nil} ->
          name = PageName.from_slug(slug)
          form = if Ash.can?({Page, :create}, scope), do: creation_form(scope, name)

          {:ok,
           %{
             page: nil,
             title: name,
             active_section: "wiki",
             variant_data: %{resource: nil, slug: slug, creation_form: form}
           }}

        {:error, error} ->
          {:error, error}
      end
    else
      {:ok, nil}
    end
  end

  @impl true
  def handle_event(
        "creation:validate",
        %{"page" => params},
        %{assigns: %{variant_data: %{creation_form: %Phoenix.HTML.Form{} = form} = data}} = socket
      ) do
    form = AshPhoenix.Form.validate(form, params)
    socket = socket |> assign(variant_data: %{data | creation_form: form})

    {:noreply, socket}
  end

  def handle_event(
        "creation:create",
        %{"page" => params},
        %{assigns: %{variant_data: %{creation_form: %Phoenix.HTML.Form{} = form} = data}} = socket
      ) do
    case AshPhoenix.Form.submit(form, params: params) do
      {:ok, page} ->
        {:noreply, push_navigate(socket, to: Path.to(socket.assigns.scope, page))}

      {:error, form} ->
        socket = socket |> assign(variant_data: %{data | creation_form: form})

        {:noreply, socket}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(
        %Notification{
          resource: Page,
          action: %{name: :create},
          data: %Page{space_id: space_id, slug: slug, topic_id: nil, membership_id: nil} = page
        },
        %{
          assigns: %{
            scope: %{space: %{id: space_id}} = scope,
            variant_data: %{resource: nil, slug: slug}
          }
        } = socket
      ) do
    socket =
      socket
      |> assign(page_data(page))
      |> assign(:page_path, Path.to(scope, page))

    {:noreply, socket}
  end

  def handle_info(_notification, socket), do: {:noreply, socket}

  attr :scope, Lex.Scope, required: true

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.wiki(@scope)} class="clickable">Wiki</.link>
    """
  end

  attr :form, Phoenix.HTML.Form, default: nil
  attr :author, :map, default: nil
  attr :backlinks, :map, required: true
  attr :resource, Page, required: true
  attr :scope, Lex.Scope, required: true

  def info(assigns) do
    ~H"""
    <Rename.render form={@form} label="Page name" resource={@resource} scope={@scope} />
    <ResourceInfo.created_by
      :if={!@form}
      author={@author}
      data-testid="page-author"
      inserted_at={@resource.inserted_at}
      scope={@scope}
    />
    <Backlinks.render :if={!@form} backlinks={@backlinks} scope={@scope} />
    """
  end

  attr :variant_data, :map, required: true
  slot :editor, required: true

  def body(%{variant_data: %{resource: nil, creation_form: form}} = assigns) do
    assigns = assigns |> assign(form: form)

    ~H"""
    <section class="mx-auto mt-16 max-w-2xs space-y-2 text-center" data-testid="missing-page">
      <h2 class="text-xl font-semibold">This page doesn’t exist</h2>
      <p :if={@form} class="text-base-content/60">Choose a title to create a new page.</p>
      <p :if={!@form} class="text-base-content/60">You don’t have permission to create it.</p>

      <.form
        :if={@form}
        for={@form}
        id="page-creation-form"
        class="space-y-4"
        data-testid="page-creation-form"
        phx-change="variant:creation:validate"
        phx-submit="variant:creation:create"
      >
        <.input
          autocomplete="off"
          field={@form[:name]}
          placeholder="Page title"
          phx-hook="CapitalizeFirstLetter"
        />
        <div
          :if={slug = preview_slug(@form)}
          class="text-sm text-base-content/50"
          data-testid="page-slug-preview"
        >
          /wiki/{slug}
        </div>
        <button type="submit" class="btn btn-info">Create page</button>
      </.form>
    </section>
    """
  end

  def body(assigns) do
    ~H"""
    {render_slot(@editor)}
    """
  end

  defp page_data(page) do
    %{page: page, title: page.name, active_section: "wiki", variant_data: %{resource: page}}
  end

  defp creation_form(scope, name) do
    Page
    |> AshPhoenix.Form.for_create(:create, as: "page", params: %{"name" => name}, scope: scope)
    |> to_form()
  end

  defp preview_slug(form) do
    case PageName.slug(form[:name].value) do
      {:ok, slug} -> slug
      {:error, _error} -> nil
    end
  end
end
