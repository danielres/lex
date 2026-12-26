defmodule LexWeb.PageLive do
  @moduledoc "Shared LiveView for wiki, topic, and member detail pages."

  use LexWeb, :live_view
  use LiveDelegate

  alias __MODULE__, as: This
  alias Ash.Error.Query.NotFound
  alias Lex.Accounts.Membership
  alias Lex.Wiki.Page
  alias LexWeb.Components.Dropdown
  alias LexWeb.Components.Shortcut
  alias LexWeb.Layouts
  alias LexWeb.Live.PageEditor
  alias LexWeb.Live.PageEditor.Editing
  alias LexWeb.Live.PageRepository
  alias LexWeb.Live.Revisions
  alias LexWeb.Live.Tagging.Relevancy
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:editing, Editing, info: false)
  delegate(:delete, This.Delete, mount: false, info: false)
  delegate(:rename, This.Rename, mount: false, info: :all)
  delegate(:page_repository, PageRepository, events: false, info: :all)
  delegate(:revisions, Revisions, info: :all)
  delegate(:relevancy, Relevancy, info: :all)
  delegate(:backlinks, This.Backlinks, mount: false, info: :all)
  delegate(:variant, This.Variant, mount: false, info: :all)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    if connected?(socket), do: Lex.Wiki.subscribe(socket.assigns.scope)

    connect_params = get_connect_params(socket) || %{}

    socket =
      socket
      |> delegate_mount(params, session)
      |> This.Rename.reset()
      |> assign(:local_settings, Map.get(connect_params, "local_settings", %{}))

    {:ok, socket}
  end

  @impl true
  def handle_params(%{"slug" => slug} = params, uri, socket) do
    uri = URI.parse(uri)
    %{variant: variant} = Phoenix.Router.route_info(socket.router, "GET", uri.path, uri.host)

    with :canonical <- canonicalize(variant, socket, slug, params["revision_number"]) do
      load_page(socket, variant, slug, uri.path, params["revision_number"])
    end
  end

  defp canonicalize(This.Wiki, socket, slug, revision),
    do: This.Wiki.canonicalize(socket, slug, revision)

  defp canonicalize(_variant, _socket, _slug, _revision), do: :canonical

  defp load_page(socket, variant, slug, path, revision_number) do
    previous_resource = get_in(socket.assigns, [:variant_data, :resource])

    result =
      case socket.assigns do
        %{variant: ^variant, variant_data: %{resource: %{slug: ^slug}}} -> {:ok, socket}
        _ -> load_variant(socket, variant, slug)
      end

    case result do
      {:ok, socket} ->
        socket = preserve_editing_session(socket, previous_resource)
        {:noreply, prepare_page(socket, slug, path, revision_number)}

      {:redirect, path, message} ->
        {:noreply, socket |> Toast.put_toast(:error, message) |> push_navigate(to: path)}
    end
  end

  defp preserve_editing_session(
         %{
           assigns: %{
             live_action: :editing,
             variant_data: %{resource: %{__struct__: type, id: id}}
           }
         } =
           socket,
         %{__struct__: type, id: id}
       ),
       do: socket

  defp preserve_editing_session(socket, _previous_resource) do
    socket
    |> Editing.cancel_pending_save()
    |> assign(:pending_page_path, nil)
  end

  defp prepare_page(socket, slug, path, revision_number) do
    live_action = socket.assigns.live_action
    scope = socket.assigns.scope
    resource = socket.assigns.variant_data.resource

    if is_nil(resource) and live_action == :revisions do
      raise NotFound, resource: socket.assigns.variant.resource(), primary_key: %{slug: slug}
    end

    page_path = if resource, do: Path.to(scope, resource), else: path

    socket
    |> assign(page_path: page_path)
    |> Revisions.reload(revision_number)
  end

  defp load_variant(socket, variant, slug) do
    scope = socket.assigns.scope
    local_settings = socket.assigns.local_settings

    case scope |> variant.load(slug, local_settings) do
      {:ok, %{} = data} ->
        socket =
          socket
          |> assign(data)
          |> This.Rename.reset()
          |> Relevancy.reset()
          |> assign(:info_author, nil)
          |> variant.after_load()
          |> This.Backlinks.reset()
          |> assign(:variant, variant)
          |> PageRepository.reload()

        {:ok, socket}

      {:redirect, _path, _message} = redirect ->
        redirect

      {:ok, nil} ->
        raise NotFound, resource: variant.resource(), primary_key: %{slug: slug}

      {:error, error} ->
        raise error
    end
  end

  @impl true
  def handle_event(event, _params, %{assigns: %{variant_data: %{resource: nil}}} = socket)
      when event in ~w(editing:toggle info:open revisions:toggle revisions:start_restore revisions:save_restored),
      do: {:noreply, socket}

  def handle_event("editing:toggle", _params, %{assigns: %{live_action: :show}} = socket) do
    resource = socket.assigns.variant_data.resource
    socket = PageEditor.start_editing(socket, &Page.Host.prepare_page(&1, resource))

    {:noreply, socket}
  end

  def handle_event("editing:toggle", _params, socket), do: {:noreply, socket}

  def handle_event("editing:done", _params, %{assigns: %{live_action: :editing}} = socket) do
    socket = socket |> PageEditor.transition(&finish_editing/1)

    {:noreply, socket}
  end

  def handle_event("info:open", _params, socket) do
    socket = PageEditor.transition(socket, &open_info/1)

    {:noreply, socket}
  end

  def handle_event("info:done", _params, %{assigns: %{live_action: :info}} = socket) do
    socket = socket |> assign(live_action: :show)

    {:noreply, socket}
  end

  def handle_event("rename:start", _params, %{assigns: %{live_action: :show}} = socket) do
    resource = socket.assigns.variant_data.resource
    scope = socket.assigns.scope

    if This.Rename.can_rename?(resource, scope) do
      {:noreply, socket |> Relevancy.collapse() |> This.Backlinks.close() |> This.Rename.start()}
    else
      {:noreply, socket}
    end
  end

  def handle_event("backlinks:toggle", _params, socket) do
    if socket.assigns.backlinks.available? do
      {:noreply, socket |> Relevancy.collapse() |> This.Backlinks.toggle()}
    else
      {:noreply, socket}
    end
  end

  def handle_event("relevancy:toggle", params, socket) do
    Relevancy.handle_event("toggle", params, This.Backlinks.close(socket))
  end

  def handle_event("revisions:toggle", _params, %{assigns: %{live_action: :show}} = socket) do
    scope = socket.assigns.scope
    resource = socket.assigns.variant_data.resource
    path = Path.revisions(scope, resource)
    socket = socket |> push_patch(to: path)

    {:noreply, socket}
  end

  def handle_event("revisions:done", _params, %{assigns: %{live_action: :revisions}} = socket) do
    socket = socket |> return_to_page()

    {:noreply, socket}
  end

  def handle_event("revisions:start_restore", _params, socket) do
    scope = socket.assigns.scope
    resource = socket.assigns.variant_data.resource
    can_edit? = scope |> Page.Host.can_edit_page?(resource)
    socket = socket |> Revisions.start_restore(can_edit?)

    {:noreply, socket}
  end

  def handle_event("revisions:save_restored", params, socket),
    do: socket |> Revisions.save_restored(params, &return_to_page/1)

  def handle_event(event, _params, socket)
      when event in ~w(editing:done info:done revisions:done revisions:toggle show:done),
      do: {:noreply, socket}

  def handle_event("page_repository:" <> event, params, socket)
      when event in ["ensure", "resolve", "load_content", "save"],
      do: PageRepository.handle_event(event, params, socket)

  def handle_event("page_repository:" <> _event, _params, socket),
    do: {:reply, %{ok: false}, socket}

  # Stop dispatch before delegates try to reload the deleted resource.
  @impl true
  def handle_info(
        %Ash.Notifier.Notification{
          resource: type,
          action: %{name: :destroy},
          data: %{id: id} = resource
        },
        %{assigns: %{variant_data: %{resource: %{__struct__: type, id: id}}}} = socket
      )
      when type in [Page, Lex.Topics.Topic] do
    {:noreply, This.Delete.deleted(socket, resource)}
  end

  attr :active_section, :string, required: true
  attr :backlinks, :map, required: true
  attr :editing, :map, required: true
  attr :flash, :map, required: true
  attr :rename_form, Phoenix.HTML.Form, default: nil
  attr :live_action, :atom, required: true
  attr :page, Lex.Wiki.Page, default: nil
  attr :page_repository, :map, required: true
  attr :relevancy, :map, required: true
  attr :revisions, :map, required: true
  attr :scope, Lex.Scope, required: true
  attr :socket, Phoenix.LiveView.Socket, required: true
  attr :ui, :map, required: true
  attr :variant, :atom, required: true
  attr :variant_data, :map, required: true

  @impl true
  def render(assigns) do
    live_action = assigns.live_action
    info? = live_action not in [:show, :editing, :rename, :revisions]
    editing? = live_action == :editing
    can_edit? = assigns.scope |> Page.Host.can_edit_page?(assigns.variant_data.resource)

    done_event =
      case live_action do
        :show -> nil
        action when action in [:info, :editing, :rename, :revisions] -> "#{action}:done"
        action -> "variant:#{action}:done"
      end

    assigns =
      assigns
      |> assign(:info?, info?)
      |> assign(:editing?, editing?)
      |> assign(:show_relevancy?, live_action == :show and not is_nil(assigns.relevancy.target))
      |> assign(:can_edit?, can_edit?)
      |> assign(:done_event, done_event)

    ~H"""
    <Layouts.app active={@active_section} flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <:page_head>
        <Layouts.page_head
          collapse?={@live_action != :show}
          dialog?={@info? || @live_action == :revisions}
          toolbar?={@editing?}
          done_event={@done_event}
        >
          <:crumb>
            <.variant_crumbs module={@variant} scope={@scope} />
          </:crumb>
          <:title>{@title}</:title>

          <:actions :if={@variant_data.resource}>
            <Dropdown.render id="more-actions-dropdown" content_class="overflow-visible dropdown-end">
              <span class="btn btn-sm btn-circle hover:bg-info border-none">
                <.icon name="hero-ellipsis-horizontal" />
              </span>

              <:content>
                <Dropdown.wrapper class="w-42 mt-0 text-sm">
                  <button
                    type="button"
                    class="clickable flex justify-between items-center"
                    data-testid="revisions-toggle"
                    phx-click="revisions:toggle"
                    popovertarget="more-actions-dropdown"
                    popovertargetaction="hide"
                  >
                    <span class="flex gap-3 items-center">
                      <.icon name="hero-clock-solid" /> Versions
                    </span>
                    <span class="badge badge-sm px-1" data-testid="page-versions-count">
                      {@revisions.latest_number || 0}
                    </span>
                  </button>

                  <button
                    :if={This.Rename.can_rename?(@variant_data.resource, @scope)}
                    type="button"
                    class="clickable flex justify-between items-center"
                    data-testid="rename-start"
                    phx-click="rename:start"
                    popovertarget="more-actions-dropdown"
                    popovertargetaction="hide"
                  >
                    <span class="flex gap-3 items-center">
                      <.icon name="hero-pencil-square-mini" /> Rename
                    </span>
                  </button>

                  <This.Delete.render_button resource={@variant_data.resource} scope={@scope} />
                </Dropdown.wrapper>
              </:content>
            </Dropdown.render>

            <This.Backlinks.render_button :if={@live_action == :show} backlinks={@backlinks} />
            <Relevancy.render_button :if={@show_relevancy?} data={@relevancy} class="ml-auto" />
            <PageEditor.render_button :if={@can_edit?} active?={false} saving?={false} />
          </:actions>

          <:dialog>
            <div :if={@info?} class="pt-1 space-y-4">
              <.variant_info
                module={@variant}
                author={@info_author}
                resource={@variant_data.resource}
                scope={@scope}
              />
            </div>

            <Revisions.render_dialog
              :if={@live_action == :revisions}
              can_edit?={@can_edit?}
              revision_path={&Path.to(@scope, @variant_data.resource, &1)}
              revisions={@revisions}
              scope={@scope}
            />
          </:dialog>

          <:toolbar>
            <PageEditor.toolbar_target :if={@page} page={@page} />
          </:toolbar>
        </Layouts.page_head>
      </:page_head>

      <:page_extras :if={@live_action == :rename}>
        <div
          id="page-rename"
          class={[
            "container py-3",
            "border-b border-base-content/10",
            "bg-base-300"
          ]}
        >
          <This.Rename.render form={@rename_form} resource={@variant_data.resource} scope={@scope} />
        </div>
      </:page_extras>

      <:page_extras :if={@live_action == :show}>
        <%= if This.Backlinks.open?(@backlinks) do %>
          <This.Backlinks.render backlinks={@backlinks} scope={@scope} />
        <% else %>
          <Relevancy.render :if={@show_relevancy?} data={@relevancy} scope={@scope} />
        <% end %>
      </:page_extras>

      <.variant_body
        module={@variant}
        scope={@scope}
        variant_data={@variant_data}
        live_action={@live_action}
      >
        <:editor :if={@page}>
          <PageEditor.content
            can_edit?={@can_edit?}
            live_action={@live_action}
            page={@page}
            page_repository={@page_repository}
            revisions={@revisions}
            saving?={not is_nil(@editing.pending_save)}
            scope={@scope}
          />
        </:editor>
      </.variant_body>
    </Layouts.app>
    """
  end

  defp open_info(socket) do
    scope = socket.assigns.scope
    resource = socket.assigns.variant_data.resource

    author =
      case resource do
        %Lex.Topics.Topic{author_id: author_id} when not is_nil(author_id) ->
          Membership.find_active_by_user!(scope, author_id)

        _resource ->
          nil
      end

    assign(socket, info_author: author, live_action: :info)
  end

  defp return_to_page(socket), do: socket |> push_patch(to: socket.assigns.page_path)

  defp finish_editing(socket) do
    path = socket.assigns.pending_page_path

    socket =
      socket
      |> assign(live_action: :show)
      |> assign(pending_page_path: nil)

    if path && path != socket.assigns.page_path,
      do: socket |> push_patch(to: path, replace: true),
      else: socket
  end

  attr :module, :atom, required: true
  attr :scope, Lex.Scope, required: true

  defp variant_crumbs(assigns) do
    {module, assigns} = Map.pop!(assigns, :module)

    case module do
      This.Member -> This.Member.crumbs(assigns)
      This.Topic -> This.Topic.crumbs(assigns)
      This.Wiki -> This.Wiki.crumbs(assigns)
    end
  end

  attr :module, :atom, required: true
  attr :author, Membership, default: nil
  attr :resource, :map, required: true
  attr :scope, Lex.Scope, required: true

  defp variant_info(assigns) do
    {module, assigns} = Map.pop!(assigns, :module)

    case module do
      This.Member -> This.Member.info(assigns)
      This.Topic -> This.Topic.info(assigns)
      This.Wiki -> This.Wiki.info(assigns)
    end
  end

  attr :module, :atom, required: true
  attr :scope, Lex.Scope, required: true
  attr :variant_data, :map, required: true
  attr :live_action, :atom, required: true
  slot :editor, required: true

  defp variant_body(assigns) do
    {module, assigns} = Map.pop!(assigns, :module)

    case module do
      This.Member -> This.Member.body(assigns)
      This.Topic -> This.Topic.body(assigns)
      This.Wiki -> This.Wiki.body(assigns)
    end
  end
end
