defmodule LexWeb.ItemsLive.Types do
  use LexWeb, :live_view
  use LiveDelegate, path: [:types]

  alias Ash.Notifier.Notification
  alias Lex.Items, as: Catalog
  alias Lex.Items.ItemType
  alias Lex.Items.Schema.Presets

  def on_mount(_params, _session, socket), do: load(socket)

  @impl true
  def handle_info(%Notification{resource: ItemType}, socket), do: {:noreply, load(socket)}

  def for_item(_types, nil), do: nil
  def for_item(types, %{"type_id" => id}), do: Catalog.find_type_schema(types, id)

  defp load(socket) do
    case Catalog.list_type_schemas(socket.assigns.scope) do
      {:ok, types} ->
        delegate_assign(socket, types)

      {:error, _error} ->
        socket
        |> assign_new(:types, &Presets.all/0)
        |> put_flash(:error, "Could not load item types.")
    end
  end
end
