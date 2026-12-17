defmodule LexWeb.ItemsLive.Items do
  use LexWeb, :live_view
  use LiveDelegate, path: [:items]

  alias __MODULE__, as: This
  alias Ash.Notifier.Notification
  alias Lex.Items
  alias Lex.Items.Schema.Presets
  alias LexWeb.Router.Path

  delegate(:show, This.Show, info: false, mount: false)
  delegate(:form, This.Form, info: false)
  delegate(:taggings, This.Taggings, info: false)

  def on_mount(params, session, socket) do
    socket
    |> delegate_assign(%{preview_ids: MapSet.new()})
    |> clear_selection()
    |> stream(:items, [], dom_id: &"item-#{&1["id"]}")
    |> delegate_mount(params, session)
  end

  def reset(socket) do
    socket
    |> This.Form.reset()
    |> This.Taggings.reset()
    |> clear_selection()
  end

  defp clear_selection(socket) do
    socket
    |> delegate_assign(:selected, nil)
    |> delegate_assign(:record, nil)
  end

  @impl true
  def handle_async(:data_fetcher_lookup, result, socket),
    do: {:noreply, This.Form.finish_lookup(socket, result)}

  def refresh_previews(socket) do
    case Items.list(socket.assigns.scope) do
      {:ok, records} ->
        socket
        |> delegate_assign(:preview_ids, MapSet.new(records, & &1.id))
        |> stream(:items, Enum.map(records, &to_entry/1), reset: true)

      {:error, _error} ->
        put_flash(socket, :error, "Could not load items.")
    end
  end

  @impl true
  def handle_info(%Notification{resource: Items.Item, data: item, action: action}, socket) do
    {:noreply, sync_item(socket, action.type, item.id)}
  end

  def handle_info(%Notification{} = notification, socket),
    do: This.Taggings.handle_info(notification, socket)

  defp sync_item(socket, :destroy, id) do
    preview_ids = MapSet.delete(socket.assigns.items.preview_ids, id)

    socket =
      socket
      |> delegate_assign(:preview_ids, preview_ids)
      |> stream_delete(:items, %{"id" => id})

    if match?(%Items.Item{id: ^id}, socket.assigns.items.record) do
      push_patch(socket, to: Path.items(socket.assigns.scope), replace: true)
    else
      socket
    end
  end

  defp sync_item(socket, action, id) when action in [:create, :update] do
    case Ash.get(Items.Item, id, scope: socket.assigns.scope, not_found_error?: false) do
      {:ok, %Items.Item{} = item} ->
        preview_ids = MapSet.put(socket.assigns.items.preview_ids, id)

        socket =
          socket
          |> delegate_assign(:preview_ids, preview_ids)
          |> stream_insert(:items, to_entry(item), at: 0)

        if socket.assigns.mode == :view and
             match?(%Items.Item{id: ^id}, socket.assigns.items.record) do
          show_item(socket, item)
        else
          socket
        end

      _unavailable ->
        socket
    end
  end

  def open(socket, id) do
    scope = socket.assigns.scope

    case Ash.get(Items.Item, id, scope: scope, not_found_error?: false) do
      {:ok, %Items.Item{} = item} ->
        show_item(socket, item)

      _unavailable ->
        socket
        |> put_flash(:error, "Item not found.")
        |> push_navigate(to: Path.items(scope), replace: true)
    end
  end

  defp show_item(socket, item) do
    socket
    |> delegate_assign(:record, item)
    |> delegate_assign(:selected, to_entry(item))
    |> assign(:mode, :view)
    |> This.Taggings.open(item)
  end

  def delete(socket, id) do
    %{scope: scope, items: %{record: %Items.Item{id: ^id} = item}} = socket.assigns

    case Ash.destroy(item, scope: scope) do
      :ok ->
        push_patch(socket, to: Path.items(scope), replace: true)

      {:error, _error} ->
        put_flash(socket, :error, "Could not delete the item.")
    end
  end

  def save(socket, type, values) do
    %{scope: scope, items: %{record: record}} = socket.assigns
    attrs = Map.take(values, ["title", "fields"])

    result =
      case record do
        %Items.Item{} ->
          Ash.update(record, attrs, scope: scope)

        nil ->
          key = type["id"]
          ref = if Presets.fetch(key), do: "preset_key", else: "item_type_id"
          Ash.create(Items.Item, Map.put(attrs, ref, key), scope: scope)
      end

    case result do
      {:ok, item} ->
        if record do
          socket |> This.Form.reset() |> show_item(item)
        else
          push_patch(socket, to: Path.item(scope, item.id))
        end

      {:error, error} ->
        put_flash(socket, :error, Exception.message(error))
    end
  end

  defp to_entry(item) do
    %{
      "id" => item.id,
      "type_id" => Items.Item.type_key(item),
      "title" => item.title,
      "fields" => item.fields
    }
  end
end
