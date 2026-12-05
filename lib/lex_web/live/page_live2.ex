defmodule LexWeb.PageLive2 do
  @moduledoc "Prototype for a shared wiki, topic, and member page."

  use LexWeb, :live_view
  use LiveDelegate

  alias Ash.Error.Query.NotFound
  alias LexWeb.Layouts
  alias LexWeb.Live.PageEditor
  alias LexWeb.PageLive.PageRepository
  alias LexWeb.Router.Path
  alias LexWeb.UI

  def sync_path(socket, resource) do
    %{scope: scope, live_action: live_action, page_path: page_path} = socket.assigns
    path = Path.prototype(scope, resource)

    cond do
      live_action == :editing ->
        assign(socket, :pending_page_path, path)

      path == page_path ->
        socket

      live_action == :revisions ->
        number = socket.assigns.revisions.requested_number

        path =
          if number,
            do: Path.prototype(scope, resource, number),
            else: Path.prototype_revisions(scope, resource)

        socket |> push_patch(to: path, replace: true)

      true ->
        socket |> push_patch(to: path, replace: true)
    end
  end

  delegate(:editing, PageEditor.Editing, info: false)
  delegate(:page_repository, PageRepository, events: false, info: false)
  delegate(:revisions, PageEditor.Revisions, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    socket = socket |> delegate_mount(params, session)

    {:ok, socket}
  end

  @impl true
  def handle_params(%{"slug" => slug} = params, uri, socket) do
    uri = URI.parse(uri)
    %{variant: variant} = Phoenix.Router.route_info(socket.router, "GET", uri.path, uri.host)
    %{scope: scope, live_action: live_action} = socket.assigns
    revision_number = params["revision_number"]

    Code.ensure_loaded!(variant)

    socket =
      if function_exported?(variant, :before_load, 1),
        do: variant.before_load(socket),
        else: socket

    case scope |> variant.load(slug) do
      {:ok, %{} = data} ->
        path = Path.prototype(scope, data.variant_data.resource)

        socket =
          socket
          |> assign(data)
          |> assign(:variant, variant)
          |> assign(:page_path, path)
          |> assign(:pending_page_path, nil)
          |> PageRepository.reload()

        socket =
          if function_exported?(variant, :after_load, 1),
            do: variant.after_load(socket),
            else: socket

        socket =
          if live_action == :revisions,
            do: socket |> PageEditor.Revisions.reload(revision_number),
            else: socket

        {:noreply, socket}

      {:ok, nil} ->
        raise NotFound, resource: variant.resource(), primary_key: %{slug: slug}

      {:error, error} ->
        raise error
    end
  end

  @impl true
  def handle_event("editing:toggle", _params, %{assigns: %{live_action: :show}} = socket) do
    %{page: page, variant: variant, variant_data: variant_data} = socket.assigns

    socket =
      socket
      |> PageEditor.start_editing(fn scope ->
        if scope |> variant.can_edit?(variant_data),
          do: {:ok, page},
          else: {:error, :editing_not_permitted}
      end)

    {:noreply, socket}
  end

  def handle_event("editing:toggle", _params, socket), do: {:noreply, socket}

  def handle_event("editing:done", _params, %{assigns: %{live_action: :editing}} = socket) do
    socket = socket |> PageEditor.transition(&finish_editing/1)

    {:noreply, socket}
  end

  def handle_event("info:open", _params, socket) do
    socket = socket |> PageEditor.transition(&assign(&1, :live_action, :info))

    {:noreply, socket}
  end

  def handle_event("info:done", _params, %{assigns: %{live_action: :info}} = socket) do
    socket = socket |> assign(:live_action, :show)

    {:noreply, socket}
  end

  def handle_event("revisions:toggle", _params, %{assigns: %{live_action: :show}} = socket) do
    %{scope: scope, variant_data: data} = socket.assigns
    path = Path.prototype_revisions(scope, data.resource)
    socket = socket |> push_patch(to: path)

    {:noreply, socket}
  end

  def handle_event("revisions:done", _params, %{assigns: %{live_action: :revisions}} = socket) do
    socket = socket |> return_to_page()

    {:noreply, socket}
  end

  def handle_event("revisions:start_restore", _params, socket) do
    socket = socket |> PageEditor.Revisions.start_restore(can_edit?(socket.assigns))

    {:noreply, socket}
  end

  def handle_event("revisions:save_restored", params, socket),
    do: socket |> PageEditor.Revisions.save_restored(params, &return_to_page/1)

  def handle_event(event, _params, socket)
      when event in ~w(editing:done info:done revisions:done revisions:toggle show:done),
      do: {:noreply, socket}

  def handle_event("page_repository:" <> event, params, socket)
      when event in ["resolve", "load_content"],
      do: PageRepository.handle_event(event, params, socket)

  def handle_event("page_repository:" <> _event, _params, socket),
    do: {:reply, %{ok: false}, socket}

  def handle_event("variant:" <> event, params, socket) do
    variant = socket.assigns.variant

    if function_exported?(variant, :handle_event, 3) do
      variant.handle_event(event, params, socket)
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_info(%Ash.Notifier.Notification{} = notification, socket) do
    variant = socket.assigns.variant

    if function_exported?(variant, :handle_info, 2) do
      variant.handle_info(notification, socket)
    else
      {:noreply, socket}
    end
  end

  @impl true
  def render(assigns) do
    live_action = assigns.live_action
    info? = live_action not in [:show, :editing, :revisions]
    editing? = live_action == :editing
    can_edit? = can_edit?(assigns)

    done_event =
      case live_action do
        :show -> nil
        action when action in [:info, :editing, :revisions] -> "#{action}:done"
        action -> "variant:#{action}:done"
      end

    assigns =
      assigns
      |> assign(:info?, info?)
      |> assign(:editing?, editing?)
      |> assign(:can_edit?, can_edit?)
      |> assign(:done_event, done_event)

    ~H"""
    <Layouts.app active={@active_section} flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <:page_head>
        <Layouts.page_head
          collapse?={@editing?}
          dialog?={@info? || @live_action == :revisions}
          toolbar?={@editing?}
          done_event={@done_event}
        >
          <:crumb>
            <.variant_component
              module={@variant}
              function={:crumbs}
              scope={@scope}
            />
          </:crumb>
          <:title>{@title}</:title>

          <:actions>
            <Layouts.action_button
              icon="hero-information-circle-micro"
              phx-click="info:open"
              title="Info"
            />
            <PageEditor.Revisions.button_toggle active?={false} />

            <PageEditor.edit_button :if={@can_edit?} active?={false} saving?={false} />
          </:actions>

          <:dialog>
            <div :if={@info?} class="pt-4">
              {@variant.info(assigns)}
            </div>
            <PageEditor.Revisions.render_dialog
              :if={@live_action == :revisions}
              can_edit?={@can_edit?}
              revision_path={&Path.prototype(@scope, @variant_data.resource, &1)}
              revisions={@revisions}
              scope={@scope}
            />
          </:dialog>
          <:toolbar>
            <PageEditor.toolbar_target :if={@page} page={@page} />
          </:toolbar>
        </Layouts.page_head>
      </:page_head>

      <.variant_component
        module={@variant}
        function={:body}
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
            saving?={@editing.saving?}
            scope={@scope}
          />
        </:editor>
      </.variant_component>
    </Layouts.app>
    """
  end

  defp return_to_page(socket), do: socket |> push_patch(to: socket.assigns.page_path)

  defp finish_editing(socket) do
    path = socket.assigns.pending_page_path
    socket = socket |> assign(:live_action, :show)

    if path && path != socket.assigns.page_path,
      do: socket |> push_patch(to: path, replace: true),
      else: socket
  end

  defp can_edit?(%{scope: scope, variant: variant, variant_data: variant_data}),
    do: scope |> variant.can_edit?(variant_data)

  attr :module, :atom, required: true
  attr :function, :atom, required: true
  attr :variant_data, :map, default: %{}
  attr :scope, Lex.Scope, default: nil
  attr :live_action, :atom, default: :show
  slot :editor

  defp variant_component(%{module: module, function: function} = assigns) do
    apply(module, function, [Map.drop(assigns, [:module, :function])])
  end
end
