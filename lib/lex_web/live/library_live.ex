defmodule LexWeb.LibraryLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Lex.Library.Automations
  alias Lex.Scope
  alias LexWeb.LibraryLive.ItemType
  alias LexWeb.UI

  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    socket =
      socket
      |> delegate_mount(params, session)
      |> assign(
        ready?: false,
        mode: :list,
        items: [],
        presets: ItemType.presets(),
        custom_types: [],
        selected_type: nil,
        selected_item: nil,
        item_values: %{},
        item_errors: %{},
        type_json: nil,
        type_error: nil,
        storage_error?: false
      )
      |> stream(:items, [], dom_id: &"library-item-#{&1["id"]}")

    {:ok, socket}
  end

  @impl true
  def handle_event("library:restore", snapshot, %{assigns: %{ready?: false}} = socket)
      when is_map(snapshot) do
    custom_types = ItemType.restore_types(snapshot["types"])
    socket = assign(socket, custom_types: custom_types)
    items = ItemType.restore_items(snapshot["items"], types(socket.assigns))

    {:noreply, socket |> assign(ready?: true, items: items) |> stream(:items, items, reset: true)}
  end

  def handle_event("library:storage-error", _params, socket) do
    {:noreply, assign(socket, storage_error?: true)}
  end

  def handle_event("back", _params, socket) do
    {:noreply, assign(socket, mode: :list, selected_item: nil)}
  end

  def handle_event("view", %{"id" => id}, socket) do
    case Enum.find(socket.assigns.items, &(&1["id"] == id)) do
      nil -> {:noreply, socket}
      item -> {:noreply, assign(socket, mode: :view, selected_item: item)}
    end
  end

  def handle_event("delete", %{"id" => id}, %{assigns: %{selected_item: %{"id" => id}}} = socket) do
    items = Enum.reject(socket.assigns.items, &(&1["id"] == id))

    {:noreply,
     socket
     |> assign(items: items, mode: :list, selected_item: nil)
     |> stream_delete_by_dom_id(:items, "library-item-#{id}")
     |> push_event("library:store", %{collection: "items", id: id})}
  end

  def handle_event("add-item", _params, %{assigns: %{ready?: true}} = socket) do
    [type | _] = types(socket.assigns)

    {:noreply,
     assign(socket, mode: :add_item, selected_type: type, item_values: %{}, item_errors: %{})}
  end

  def handle_event(
        "choose-type",
        %{"item" => %{"type_id" => id}},
        %{assigns: %{mode: :add_item}} = socket
      ) do
    case find_type(types(socket.assigns), id) do
      nil -> {:noreply, socket}
      type -> {:noreply, assign(socket, selected_type: type, item_values: %{}, item_errors: %{})}
    end
  end

  def handle_event("save-item", %{"item" => params}, %{assigns: %{mode: :add_item}} = socket) do
    type = socket.assigns.selected_type
    {values, errors} = ItemType.validate_item(type, params)

    if errors == %{} do
      item = Map.merge(values, %{"id" => Ecto.UUID.generate(), "type_id" => type["id"]})

      {:noreply,
       socket
       |> assign(items: [item | socket.assigns.items], mode: :list)
       |> stream_insert(:items, item, at: 0)
       |> push_event("library:store", %{collection: "items", id: item["id"], entry: item})}
    else
      {:noreply, assign(socket, item_values: values, item_errors: errors)}
    end
  end

  def handle_event("add-type", _params, %{assigns: %{ready?: true}} = socket) do
    if Scope.space_owner?(socket.assigns.scope) do
      {:noreply, assign(socket, mode: :add_type, type_json: ItemType.example(), type_error: nil)}
    else
      {:noreply, socket}
    end
  end

  def handle_event(
        "save-type",
        %{"type" => %{"json" => json}},
        %{assigns: %{mode: :add_type}} = socket
      )
      when is_binary(json) do
    if Scope.space_owner?(socket.assigns.scope) do
      case ItemType.parse(json, Ecto.UUID.generate()) do
        {:ok, type} ->
          {:noreply,
           socket
           |> assign(custom_types: socket.assigns.custom_types ++ [type], mode: :list)
           |> push_event("library:store", %{collection: "types", id: type["id"], entry: type})}

        {:error, message} ->
          {:noreply, assign(socket, type_json: json, type_error: message)}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("library:paste", %{"type_id" => id, "field" => field, "url" => url}, socket) do
    with :add_item <- socket.assigns.mode,
         %{"id" => ^id, "automation" => %{"on_paste" => ^field, "action" => action}} <-
           socket.assigns.selected_type,
         true <- is_binary(url) and ItemType.valid_url?(url),
         {:ok, timestamp} <- Automations.run(action) do
      {:reply, %{timestamp: timestamp}, socket}
    else
      _other -> {:reply, %{}, socket}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp types(assigns), do: assigns.presets ++ assigns.custom_types
  defp find_type(types, id), do: Enum.find(types, &(&1["id"] == id))
end
