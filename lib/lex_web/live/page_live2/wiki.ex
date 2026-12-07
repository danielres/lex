defmodule LexWeb.PageLive2.Wiki do
  use LexWeb, :live_view

  alias Ash.Notifier.Notification
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageName
  alias Lex.Wiki.PageSlug
  alias LexWeb.PageLive2.Rename
  alias LexWeb.Router.Path
  alias Utils.Time

  def after_load(socket), do: socket

  def resource, do: Page

  def load(scope, slug, _local_settings) do
    if PageSlug.valid?(slug) do
      case Page.fetch_by_slug(scope, slug) do
        {:ok, %Page{} = page} ->
          {:ok,
           %{
             page: page,
             title: page.name,
             active_section: "wiki",
             variant_data: %{resource: page}
           }}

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
        {:noreply, push_navigate(socket, to: Path.prototype(socket.assigns.scope, page))}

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
    {:noreply, push_navigate(socket, to: Path.prototype(scope, page), replace: true)}
  end

  def handle_info(_notification, socket), do: {:noreply, socket}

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
