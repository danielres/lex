defmodule LexWeb.ItemsLive.Types do
  use LexWeb, :live_view
  use LiveDelegate, path: [:types]

  alias Lex.Items
  alias Lex.Items.Schema.Presets

  def on_mount(_params, _session, socket), do: load(socket)

  def for_item(_types, nil), do: nil
  def for_item(types, %{"type_id" => id}), do: Items.find_type_schema(types, id)

  def load(socket) do
    case Items.list_type_schemas(socket.assigns.scope) do
      {:ok, types} ->
        delegate_assign(socket, types)

      {:error, _error} ->
        socket
        |> assign_new(:types, &Presets.all/0)
        |> put_flash(:error, "Could not load item types.")
    end
  end
end
