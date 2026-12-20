defmodule LexWeb.ItemsLive.Index do
  use LexWeb, :live_view
  use LiveDelegate, path: [:index]

  alias Ash.Notifier.Notification
  alias Lex.Items
  alias LexWeb.ItemsLive
  alias LexWeb.ItemsLive.Components
  alias LexWeb.Router.Path

  def on_mount(_params, _session, socket) do
    socket
    |> delegate_assign(%{preview_ids: MapSet.new()})
    |> stream(:items, [], dom_id: &"item-#{&1["id"]}")
    |> refresh_previews()
  end

  def refresh_previews(socket) do
    case Items.list(socket.assigns.scope) do
      {:ok, records} ->
        socket
        |> delegate_assign(:preview_ids, MapSet.new(records, & &1.id))
        |> stream(:items, Enum.map(records, &ItemsLive.to_entry/1), reset: true)

      {:error, _error} ->
        put_flash(socket, :error, "Could not load items.")
    end
  end

  @impl true
  def handle_info(%Notification{action: %{type: :destroy}, data: %{id: id}}, socket) do
    {:noreply, socket |> remove(id) |> ItemsLive.deleted(id)}
  end

  def handle_info(%Notification{data: %{id: id}}, socket) do
    case ItemsLive.fetch_item(socket, id) do
      {:ok, %Items.Item{} = item} ->
        {:noreply, socket |> upsert(item) |> ItemsLive.updated(item)}

      _unavailable ->
        {:noreply, socket}
    end
  end

  defp remove(socket, id) do
    socket
    |> delegate_assign(:preview_ids, MapSet.delete(socket.assigns.index.preview_ids, id))
    |> stream_delete(:items, %{"id" => id})
  end

  defp upsert(socket, item) do
    socket
    |> delegate_assign(:preview_ids, MapSet.put(socket.assigns.index.preview_ids, item.id))
    |> stream_insert(:items, ItemsLive.to_entry(item), at: 0)
  end

  attr :scope, :map, required: true
  attr :class, :string, default: ""
  attr :empty?, :boolean, required: true
  attr :item_stream, :any, required: true
  attr :types, :list, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <section class={@class}>
      <p :if={@empty?} class="text-sm opacity-70">No items yet.</p>

      <ul
        id="items"
        phx-update="stream"
        class={[
          "grid grid-cols-[1fr_auto]",
          "gap-x-4",
          "items-baseline"
        ]}
      >
        <li :for={{dom_id, item} <- @item_stream} id={dom_id} class="contents">
          <.item_row
            scope={@scope}
            item={item}
            type={ItemsLive.Types.for_item(@types, item)}
          />
        </li>
      </ul>
    </section>
    """
  end

  attr :scope, :map, required: true
  attr :item, :map, required: true
  attr :type, :map, required: true

  defp item_row(assigns) do
    fields =
      if assigns.type, do: Items.Schema.presentation_fields(assigns.type, "preview"), else: []

    previews =
      for field <- fields,
          field.key != "title",
          value = Items.Schema.item_value(assigns.item, field.key),
          value != "" do
        preview_value(field.type, value)
      end

    assigns = assign(assigns, :previews, previews)

    ~H"""
    <.link
      patch={Path.item(@scope, @item["id"])}
      class={[
        "[&>*]:opacity-80",
        "[&>*]:transition",
        "hover:[&>*]:opacity-100",
        "col-span-full grid grid-cols-subgrid",
        "items-baseline",
        "py-2 border-b border-base-content/20",
        "text-sm"
      ]}
    >
      <div class="flex flex-wrap min-w-0 items-baseline gap-x-2">
        <span class="truncate max-w-64">{@item["title"]}</span>
        <span
          :for={{type, value} <- @previews}
          class="shrink-[13] max-w-42 truncate text-xs opacity-60"
        >
          <Components.FieldValue.render type={type} value={value} />
        </span>
      </div>
      <Components.type_name :if={@type} name={@type["name"]} class="justify-self-end" />
    </.link>
    """
  end

  defp preview_value("url", value) do
    host = URI.parse(value).host || value
    {"text", String.replace_prefix(host, "www.", "")}
  end

  defp preview_value("multiline_text", value) do
    first_line = value |> String.split(["\n", "\r"], parts: 2) |> hd()
    {"text", first_line}
  end

  defp preview_value(type, value), do: {type, value}
end
