defmodule LexWeb.LibraryLive.Items do
  use LexWeb, :live_view
  use LiveDelegate, path: [:items]

  alias LexWeb.LibraryLive.Items.FieldValue
  alias LexWeb.LibraryLive.Items.Form
  alias LexWeb.LibraryLive.Items.MediaEmbed
  alias LexWeb.LibraryLive.Types
  alias LexWeb.LibraryLive.Types.Definition

  def on_mount(_params, _session, socket) do
    socket
    |> delegate_assign(%{records: [], selected: nil})
    |> stream(:items, [], dom_id: &"library-item-#{&1["id"]}")
    |> Form.mount()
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

  def close(socket) do
    socket
    |> delegate_assign(:selected, nil)
    |> Form.close()
  end

  @impl true
  def handle_event("view", %{"id" => id}, socket) do
    case Enum.find(socket.assigns.items.records, &(&1["id"] == id)) do
      nil -> {:noreply, socket}
      item -> {:noreply, socket |> assign(:mode, :view) |> delegate_assign(:selected, item)}
    end
  end

  def handle_event(
        "edit-item",
        _params,
        %{assigns: %{mode: :view, items: %{selected: item}}} = socket
      ) do
    type = Types.fetch(socket.assigns.types, item["type_id"])
    {:noreply, socket |> assign(:mode, :edit_item) |> Form.open(type, item)}
  end

  def handle_event("cancel-edit-item", _params, %{assigns: %{mode: :edit_item}} = socket) do
    {:noreply, socket |> Form.close() |> assign(:mode, :view)}
  end

  def handle_event(
        "delete",
        %{"id" => id},
        %{assigns: %{mode: :view, items: %{selected: %{"id" => id}}}} = socket
      ) do
    items = Enum.reject(socket.assigns.items.records, &(&1["id"] == id))

    {:noreply,
     socket
     |> assign(:mode, :list)
     |> delegate_assign(:records, items)
     |> close()
     |> stream_delete_by_dom_id(:items, "library-item-#{id}")
     |> push_event("library:store", %{collection: "items", id: id})}
  end

  def handle_event("add-item", _params, %{assigns: %{ready?: true}} = socket) do
    [type | _] = Types.all(socket.assigns.types)
    {:noreply, socket |> close() |> assign(:mode, :add_item) |> Form.open(type, nil)}
  end

  def handle_event(
        "choose-type",
        %{"item" => %{"type_id" => id}},
        %{assigns: %{mode: :add_item}} = socket
      ) do
    case Types.fetch(socket.assigns.types, id) do
      nil -> {:noreply, socket}
      type -> {:noreply, Form.open(socket, type, nil)}
    end
  end

  def handle_event("item-change", %{"item" => params}, %{assigns: %{mode: mode}} = socket)
      when mode in [:add_item, :edit_item] do
    {:noreply, Form.change(socket, params)}
  end

  def handle_event("item-back", _params, %{assigns: %{mode: mode}} = socket)
      when mode in [:add_item, :edit_item] do
    {:noreply, Form.previous_step(socket)}
  end

  def handle_event("save-item", params, %{assigns: %{mode: mode}} = socket)
      when mode in [:add_item, :edit_item] do
    %{items: %{selected: original}} = socket.assigns

    case Form.submit(socket, Map.get(params, "item", %{}), original) do
      {:continue, socket} -> {:noreply, socket}
      {:ok, socket, type, values} -> {:noreply, save(socket, type, values)}
    end
  end

  def handle_event(
        "paste",
        %{"type_id" => id, "field" => field, "url" => url},
        %{assigns: %{mode: mode}} = socket
      )
      when mode in [:add_item, :edit_item] do
    {:noreply, Form.paste(socket, id, field, url)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  attr :class, :string, default: ""
  attr :ready?, :boolean, required: true
  attr :items, :map, required: true
  attr :item_stream, :any, required: true
  attr :types, :map, required: true

  def index(assigns) do
    ~H"""
    <section class={@class}>
      <p :if={!@ready?} role="status">Loading Library…</p>
      <p :if={@ready? and @items.records == []} class="text-sm opacity-70">No items yet.</p>

      <ul id="library-items" phx-update="stream" class="divide-y divide-base-content/20">
        <li :for={{dom_id, item} <- @item_stream} id={dom_id}>
          <.item_row item={item} type={Types.fetch(@types, item["type_id"])} />
        </li>
      </ul>
    </section>
    """
  end

  attr :class, :string, default: ""
  attr :items, :map, required: true
  attr :types, :map, required: true

  def show(assigns) do
    ~H"""
    <section class={@class}>
      <% type = Types.fetch(@types, @items.selected["type_id"]) %>
      <.type_name name={type["name"]} class="block" />

      <div class="space-y-3">
        <%= for field <- Definition.presentation_fields(type, "view", @items.selected["provider"]) do %>
          <%= if key = field["embed"]["from"] do %>
            <MediaEmbed.render url={Definition.item_value(@items.selected, key)} />
          <% else %>
            <% value = Definition.item_value(@items.selected, field["key"]) %>
            <%= if field["key"] == "title" do %>
              <p
                :if={!is_nil(field["label_override"])}
                class={["small-caps", label_class(field)]}
              >
                {field["label"]}
              </p>
              <h2 class="text-xl font-semibold">{value}</h2>
            <% else %>
              <dl :if={value not in [nil, ""]}>
                <dt class={["small-caps", label_class(field)]}>
                  {field["label"]}
                </dt>
                <dd class="text-sm opacity-80 break-words">
                  <FieldValue.render type={field["type"]} value={value} />
                </dd>
              </dl>
            <% end %>
          <% end %>
        <% end %>
      </div>

      <div class="flex gap-2">
        <button class="btn btn-sm" phx-click={delegate_event("edit-item")} type="button">Edit item</button>
        <button
          class="btn btn-soft btn-error btn-sm"
          data-confirm="Delete this library item?"
          phx-click={delegate_event("delete")}
          phx-value-id={@items.selected["id"]}
          type="button"
        >
          Delete item
        </button>
      </div>
    </section>
    """
  end

  attr :item, :map, required: true
  attr :type, :map, required: true

  defp item_row(%{type: %{"preview" => preview}} = assigns) when is_list(preview) do
    fields = Definition.presentation_fields(assigns.type, "preview", assigns.item["provider"])
    assigns = assign(assigns, :fields, fields)

    ~H"""
    <div class="flex flex-wrap items-baseline gap-x-4 gap-y-1 py-2 text-sm">
      <%= for field <- @fields do %>
        <% value = Definition.item_value(@item, field["key"]) %>
        <div :if={value not in [nil, ""]} class="min-w-0 break-words">
          <span
            :if={!is_nil(field["label_override"])}
            class={["text-sm opacity-70", label_class(field)]}
          >
            {field["label"]}
          </span>
          <%= if field["key"] == "title" do %>
            <.view_button id={@item["id"]} class="clickable text-left">{value}</.view_button>
          <% else %>
            <div class="opacity-60 text-xs">
              <FieldValue.render type={field["type"]} value={value} />
            </div>
          <% end %>
        </div>
      <% end %>

      <.type_name name={@type["name"]} class="ml-auto" />
      <.view_button
        :if={!Enum.any?(@fields, &(&1["key"] == "title"))}
        aria_label={"View #{@item["title"]}"}
        class="btn btn-ghost btn-sm"
        id={@item["id"]}
      >
        View
      </.view_button>
    </div>
    """
  end

  defp item_row(assigns) do
    ~H"""
    <.view_button
      class="flex w-full items-baseline justify-between gap-4 py-2 text-left text-sm"
      id={@item["id"]}
    >
      <span class="clickable wrap-break-word">{@item["title"]}</span>
      <.type_name name={@type["name"]} class="shrink-0" />
    </.view_button>
    """
  end

  attr :name, :string, required: true
  attr :class, :string, default: ""

  defp type_name(assigns) do
    ~H"""
    <span class={["text-sm opacity-70 small-caps", @class]}>{@name}</span>
    """
  end

  attr :aria_label, :string, default: nil
  attr :class, :string, required: true
  attr :id, :string, required: true
  slot :inner_block, required: true

  defp view_button(assigns) do
    ~H"""
    <button
      aria-label={@aria_label}
      class={@class}
      phx-click={delegate_event("view")}
      phx-value-id={@id}
      type="button"
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  defp label_class(%{"label_override" => false}), do: "sr-only"
  defp label_class(_field), do: nil

  defp restore_items(items, types) when is_list(items) do
    type_ids = MapSet.new(types, & &1["id"])

    for %{"id" => id, "type_id" => type_id, "title" => title, "fields" => fields} = item <- items,
        Ecto.UUID.cast(id) == {:ok, id},
        MapSet.member?(type_ids, type_id),
        is_binary(title) and is_map(fields),
        do: item
  end

  defp restore_items(_items, _types), do: []

  defp save(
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
    |> Form.close()
    |> stream_insert(:items, item)
    |> push_event("library:store", %{collection: "items", id: id, entry: item})
  end

  defp save(socket, type, values) do
    item = Map.merge(values, %{"id" => Ecto.UUID.generate(), "type_id" => type["id"]})

    socket
    |> assign(:mode, :list)
    |> delegate_assign(:records, [item | socket.assigns.items.records])
    |> Form.close()
    |> stream_insert(:items, item, at: 0)
    |> push_event("library:store", %{collection: "items", id: item["id"], entry: item})
  end
end
