defmodule LexWeb.PageLive.Delete do
  use LexWeb, :live_view
  use LiveDelegate, path: [:delete]

  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias LexWeb.Router.Path

  @impl true
  def handle_event(
        "confirm",
        %{"id" => id},
        %{assigns: %{live_action: :show, variant_data: %{resource: %type{id: id}}}} = socket
      )
      when type in [Page, Topic] do
    resource = socket.assigns.variant_data.resource
    scope = socket.assigns.scope

    case Ash.destroy(resource, action: :destroy, scope: scope) do
      :ok ->
        {:noreply, deleted(socket, resource)}

      {:error, _error} ->
        {:noreply, Toast.put_toast(socket, :error, ~s(Could not delete "#{resource.name}"))}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  def deleted(socket, resource) do
    path = Path.index(socket.assigns.scope, resource)

    socket
    |> Toast.put_toast(:info, "#{resource.name} was deleted")
    |> push_navigate(to: path, replace: true)
  end

  attr :resource, :map, required: true
  attr :scope, Lex.Scope, required: true

  @impl true
  def render_button(assigns) do
    ~H"""
    <button
      :if={can_delete?(@resource, @scope)}
      type="button"
      class="clickable flex gap-3 items-center"
      data-confirm={~s(Are you sure you want to delete "#{@resource.name}"?)}
      data-testid="page-delete"
      phx-click={delegate_event("confirm")}
      phx-value-id={@resource.id}
      phx-disable-with="Deleting..."
    >
      <.icon name="hero-trash-micro" class="text-error" /> {label(@resource)}
    </button>
    """
  end

  defp can_delete?(%type{} = resource, scope) when type in [Page, Topic],
    do: Ash.can?({resource, :destroy}, scope)

  defp can_delete?(_resource, _scope), do: false

  defp label(%Page{}), do: "Delete page"
  defp label(%Topic{}), do: "Delete topic"
end
