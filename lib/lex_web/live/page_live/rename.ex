defmodule LexWeb.PageLive.Rename do
  @moduledoc """
  Handles the rename lifecycle for PageLive resources.
  """

  use LexWeb, :live_view
  use LiveDelegate, path: [:rename]

  alias Ash.Notifier.Notification
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias LexWeb.Components.ResourceRename
  alias LexWeb.Router.Path

  def reset(socket), do: socket |> assign(:rename_form, nil)

  def can_rename?(nil, _scope), do: false

  def can_rename?(resource, scope) do
    rename_action?(resource) && Ash.can?({resource, :rename}, scope)
  end

  def start(socket) do
    scope = socket.assigns.scope
    resource = socket.assigns.variant_data.resource

    form =
      resource
      |> AshPhoenix.Form.for_update(:rename, as: "rename", scope: scope)
      |> to_form()

    assign(socket, rename_form: form, live_action: :rename)
  end

  @impl true
  def handle_event(event, _params, socket) when event in ["cancel", "done"] do
    {:noreply, close_form(socket)}
  end

  def handle_event(
        "change",
        %{"rename" => params},
        %{assigns: %{live_action: :rename, rename_form: %Phoenix.HTML.Form{} = form}} = socket
      ) do
    form = AshPhoenix.Form.validate(form, params)
    socket = socket |> assign(rename_form: form)

    {:noreply, socket}
  end

  def handle_event(
        "save",
        %{"rename" => params},
        %{assigns: %{live_action: :rename, rename_form: %Phoenix.HTML.Form{} = form}} = socket
      ) do
    socket =
      case AshPhoenix.Form.submit(form, params: params) do
        {:ok, updated} ->
          socket
          |> close_form()
          |> apply_rename(updated)

        {:error, form} ->
          assign(socket, :rename_form, form)
      end

    {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(
        %Notification{resource: type, action: %{name: :rename}, data: %{id: id} = resource},
        %{assigns: %{variant_data: %{resource: %{__struct__: type, id: id}}}} = socket
      ) do
    socket = if rename_action?(resource), do: refresh(socket, type, id), else: socket
    {:noreply, socket}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  attr :form, Phoenix.HTML.Form, required: true
  attr :resource, :map, required: true
  attr :scope, Lex.Scope, required: true

  @impl true
  def render(assigns) do
    resource = assigns.resource
    scope = assigns.scope
    path = Path.to(scope, resource)
    [_, _space, relative_path] = String.split(path, "/", parts: 3)
    path_prefix = "/" <> Elixir.Path.dirname(relative_path) <> "/"
    assigns = assign(assigns, :path_prefix, path_prefix)

    ~H"""
    <ResourceRename.render_form
      cancel_event={delegate_event("cancel")}
      cancel_testid="rename-cancel"
      change_event={delegate_event("change")}
      data-testid="rename-form"
      field={@form[:name]}
      form={@form}
      id="rename-form"
      label={label(@resource)}
      path_prefix={@path_prefix}
      save_event={delegate_event("save")}
    />
    """
  end

  defp label(%Page{}), do: "Page name"
  defp label(%Topic{}), do: "Topic name"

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
    path = Path.to(scope, resource)

    cond do
      live_action == :editing ->
        assign(socket, :pending_page_path, path)

      path == page_path ->
        socket

      live_action == :revisions ->
        number = socket.assigns.revisions.requested_number

        path =
          if number,
            do: Path.to(scope, resource, number),
            else: Path.revisions(scope, resource)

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
end
