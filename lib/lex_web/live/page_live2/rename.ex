defmodule LexWeb.PageLive2.Rename do
  @moduledoc """
  Handles the rename and delete lifecycle for PageLive2 resources.

  Variants compose `render/1` into their info panels. The shared lifecycle
  expects `:rename` and `:destroy` actions, a name, a slug, and routes through
  `Path.prototype/2` and `Path.index/2`.
  """

  use LexWeb, :live_view
  use LiveDelegate, path: [:rename]

  alias Ash.Notifier.Notification
  alias Lex.Wiki.Page
  alias LexWeb.Components.ResourceInfo
  alias LexWeb.Components.ResourceRename
  alias LexWeb.Router.Path

  def reset(socket), do: socket |> assign(:info_form, nil)

  @impl true
  def handle_event("start", _params, %{assigns: %{live_action: :info}} = socket) do
    scope = socket.assigns.scope
    resource = socket.assigns.variant_data.resource

    socket =
      if rename_action?(resource) && Ash.can?({resource, :rename}, scope) do
        form =
          resource
          |> AshPhoenix.Form.for_update(:rename, as: "rename", scope: scope)
          |> to_form()

        socket
        |> assign(:info_form, form)
        |> assign(:live_action, :rename)
      else
        socket
      end

    {:noreply, socket}
  end

  def handle_event("cancel", _params, %{assigns: %{live_action: :rename}} = socket) do
    socket = socket |> reset() |> assign(:live_action, :info)

    {:noreply, socket}
  end

  def handle_event("done", _params, %{assigns: %{live_action: :rename}} = socket) do
    socket = socket |> reset() |> assign(:live_action, :show)

    {:noreply, socket}
  end

  def handle_event(
        "change",
        %{"rename" => params},
        %{assigns: %{live_action: :rename, info_form: %Phoenix.HTML.Form{} = form}} = socket
      ) do
    form = AshPhoenix.Form.validate(form, params)
    socket = socket |> assign(info_form: form)

    {:noreply, socket}
  end

  def handle_event(
        "save",
        %{"rename" => params},
        %{assigns: %{live_action: :rename, info_form: %Phoenix.HTML.Form{} = form}} = socket
      ) do
    socket =
      case AshPhoenix.Form.submit(form, params: params) do
        {:ok, updated} ->
          socket
          |> close_form()
          |> apply_rename(updated)

        {:error, form} ->
          assign(socket, :info_form, form)
      end

    {:noreply, socket}
  end

  def handle_event(
        "delete",
        _params,
        %{assigns: %{live_action: :rename, info_form: %Phoenix.HTML.Form{}}} = socket
      ) do
    scope = socket.assigns.scope
    resource = socket.assigns.variant_data.resource

    socket =
      case Ash.destroy(resource, action: :destroy, scope: scope) do
        :ok ->
          deleted(socket, resource)

        {:error, _error} ->
          Toast.put_toast(socket, :error, ~s(Could not delete "#{resource.name}"))
      end

    {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  def handle_notification(
        %{assigns: %{variant_data: %{resource: %{__struct__: type, id: id}}}} = socket,
        %Notification{resource: type, action: %{name: action}, data: %{id: id} = resource}
      )
      when action in [:rename, :destroy] do
    case {rename_action?(resource), action} do
      {true, :destroy} ->
        {:noreply, deleted(socket, resource)}

      {true, :rename} ->
        {:continue, refresh(socket, type, id)}

      {false, _action} ->
        {:continue, socket}
    end
  end

  def handle_notification(socket, _notification), do: {:continue, socket}

  attr :form, Phoenix.HTML.Form, default: nil
  attr :label, :string, required: true
  attr :resource, :map, required: true
  attr :scope, Lex.Scope, required: true

  @impl true
  def render(assigns) do
    assigns = assigns |> assign(path: Path.prototype(assigns.scope, assigns.resource))

    ~H"""
    <%= if @form do %>
      <.render_form
        deletable?={Ash.can?({@resource, :destroy}, @scope)}
        form={@form}
        label={@label}
        path={@path}
      />
    <% else %>
      <div class="flex items-center gap-2">
        <ResourceInfo.path_preview path={@path} />
        <.start_button
          :if={Ash.can?({@resource, :rename}, @scope)}
          label={"Edit #{String.downcase(@label)}"}
        />
      </div>
    <% end %>
    """
  end

  attr :label, :string, required: true

  defp start_button(assigns) do
    ~H"""
    <button
      aria-label={@label}
      class="clickable"
      data-testid="rename-start"
      phx-click={delegate_event("start")}
      type="button"
    >
      <.icon name="hero-pencil-micro" />
    </button>
    """
  end

  attr :deletable?, :boolean, required: true
  attr :form, Phoenix.HTML.Form, required: true
  attr :label, :string, required: true
  attr :path, :string, required: true

  defp render_form(assigns) do
    [_, _space, relative_path] = String.split(assigns.path, "/", parts: 3)
    path_prefix = "/" <> Elixir.Path.dirname(relative_path) <> "/"
    delete_event = if assigns.deletable?, do: delegate_event("delete")

    assigns =
      assigns
      |> assign(:delete_event, delete_event)
      |> assign(:field, assigns.form[:name])
      |> assign(:path_prefix, path_prefix)

    ~H"""
    <ResourceRename.render_form
      cancel_event={delegate_event("cancel")}
      cancel_testid="rename-cancel"
      change_event={delegate_event("change")}
      data-testid="rename-form"
      delete_event={@delete_event}
      field={@field}
      form={@form}
      id="rename-form"
      label={@label}
      path_prefix={@path_prefix}
      save_event={delegate_event("save")}
    />
    """
  end

  defp rename_action?(%{__struct__: type}) do
    Ash.Resource.Info.action(type, :rename, :update) != nil
  end

  defp refresh(socket, type, id) do
    case Ash.get(type, id, scope: socket.assigns.scope) do
      {:ok, updated} -> apply_rename(socket, updated)
      {:error, _error} -> socket
    end
  end

  defp apply_rename(socket, updated) do
    data = socket.assigns.variant_data
    previous = data.resource
    changed? = updated.name != previous.name or updated.slug != previous.slug

    if changed? do
      socket
      |> close_form()
      |> assign(:variant_data, %{data | resource: updated})
      |> assign(:title, updated.name)
      |> assign_page(updated)
      |> Toast.put_toast(:success, "Renamed")
      |> sync_path(updated)
    else
      socket
    end
  end

  defp assign_page(socket, %Page{} = page), do: assign(socket, :page, page)
  defp assign_page(socket, _resource), do: socket

  defp sync_path(socket, resource) do
    live_action = socket.assigns.live_action
    page_path = socket.assigns.page_path
    scope = socket.assigns.scope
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

        push_patch(socket, to: path, replace: true)

      true ->
        push_patch(socket, to: path, replace: true)
    end
  end

  defp close_form(socket) do
    if socket.assigns.live_action == :rename,
      do: socket |> reset() |> assign(:live_action, :show),
      else: socket
  end

  defp deleted(socket, resource) do
    path = Path.index(socket.assigns.scope, resource)

    socket
    |> Toast.put_toast(:info, "#{resource.name} was deleted")
    |> push_navigate(to: path, replace: true)
  end
end
