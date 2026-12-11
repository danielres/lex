defmodule LexWeb.LibraryLive.Items do
  use LexWeb, :live_view
  use LiveDelegate, path: [:items]

  alias LexWeb.LibraryLive.Items.Form
  alias LexWeb.LibraryLive.Items.Index
  alias LexWeb.LibraryLive.Items.Show
  alias LexWeb.LibraryLive.Types

  delegate(:index, Index, info: false, mount: false)
  delegate(:show, Show, info: false, mount: false)
  delegate(:form, Form, info: false)

  def on_mount(params, session, socket) do
    socket
    |> delegate_assign(%{records: [], selected: nil})
    |> stream(:items, [], dom_id: &"library-item-#{&1["id"]}")
    |> delegate_mount(params, session)
  end

  def restore(socket, snapshot) do
    items = restore_items(snapshot, Types.all(socket.assigns.types))

    socket
    |> delegate_assign(:records, items)
    |> refresh_previews()
  end

  def refresh_previews(socket) do
    stream(socket, :items, socket.assigns.items.records, reset: true)
  end

  def deselect(socket), do: delegate_assign(socket, :selected, nil)

  def open(socket, id) do
    case Enum.find(socket.assigns.items.records, &(&1["id"] == id)) do
      nil -> socket
      item -> socket |> delegate_assign(:selected, item) |> assign(:mode, :view)
    end
  end

  def delete(socket, id) do
    items = Enum.reject(socket.assigns.items.records, &(&1["id"] == id))

    socket
    |> assign(:mode, :list)
    |> delegate_assign(:records, items)
    |> deselect()
    |> stream_delete_by_dom_id(:items, "library-item-#{id}")
    |> push_event("library:store", %{collection: "items", id: id})
  end

  defp restore_items(items, types) when is_list(items) do
    type_ids = MapSet.new(types, & &1["id"])

    for %{"id" => id, "type_id" => type_id, "title" => title, "fields" => fields} = item <- items,
        Ecto.UUID.cast(id) == {:ok, id},
        MapSet.member?(type_ids, type_id),
        is_binary(title) and is_map(fields),
        do: item
  end

  defp restore_items(_items, _types), do: []

  def save(
        %{assigns: %{mode: :edit_item, items: %{selected: original, records: items}}} = socket,
        _type,
        values
      ) do
    id = original["id"]
    item = Map.merge(original, values)
    items = Enum.map(items, fn entry -> if entry["id"] == id, do: item, else: entry end)

    socket
    |> assign(:mode, :view)
    |> delegate_assign(:records, items)
    |> delegate_assign(:selected, item)
    |> stream_insert(:items, item)
    |> push_event("library:store", %{collection: "items", id: id, entry: item})
  end

  def save(socket, type, values) do
    item = Map.merge(values, %{"id" => Ecto.UUID.generate(), "type_id" => type["id"]})

    socket
    |> assign(:mode, :list)
    |> delegate_assign(:records, [item | socket.assigns.items.records])
    |> stream_insert(:items, item, at: 0)
    |> push_event("library:store", %{collection: "items", id: item["id"], entry: item})
  end
end
