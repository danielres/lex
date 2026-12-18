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

      <ul id="items" phx-update="stream" class="divide-y divide-base-content/20">
        <li :for={{dom_id, item} <- @item_stream} id={dom_id}>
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

  defp item_row(%{type: %{"preview" => preview}} = assigns) when is_list(preview) do
    fields = Items.Schema.presentation_fields(assigns.type, "preview")
    assigns = assigns |> assign(fields: fields)

    ~H"""
    <div class="flex flex-wrap items-baseline gap-x-4 gap-y-1 py-2 text-sm">
      <%= for field <- @fields do %>
        <% value = Items.Schema.item_value(@item, field.key) %>
        <div :if={value not in [nil, ""]} class="min-w-0 break-words">
          <span class={if field.label_hidden?, do: "sr-only", else: "text-sm opacity-70"}>
            {field.label}
          </span>
          <%= if field.key == "title" do %>
            <.view_link path={Path.item(@scope, @item["id"])} class="clickable text-left">{value}</.view_link>
          <% else %>
            <% {type, value} = preview_value(field.type, value) %>
            <div class="opacity-60 text-xs max-w-50 truncate">
              <Components.FieldValue.render type={type} value={value} />
            </div>
          <% end %>
        </div>
      <% end %>

      <Components.type_name name={@type["name"]} class="ml-auto" />

      <.view_link
        :if={!Enum.any?(@fields, &(&1.key == "title"))}
        aria_label={"View #{@item["title"]}"}
        class="btn btn-ghost btn-sm"
        path={Path.item(@scope, @item["id"])}
      >
        View
      </.view_link>
    </div>
    """
  end

  defp item_row(assigns) do
    ~H"""
    <.view_link
      class="flex w-full items-baseline justify-between gap-4 py-2 text-left text-sm"
      path={Path.item(@scope, @item["id"])}
    >
      <span class="clickable wrap-break-word">{@item["title"]}</span>
      <Components.type_name name={@type["name"]} class="shrink-0" />
    </.view_link>
    """
  end

  defp preview_value("multiline_text", value) do
    first_line = value |> String.split(["\n", "\r"], parts: 2) |> hd()
    {"text", first_line}
  end

  defp preview_value(type, value), do: {type, value}

  attr :aria_label, :string, default: nil
  attr :class, :string, required: true
  attr :path, :string, required: true
  slot :inner_block, required: true

  defp view_link(assigns) do
    ~H"""
    <.link
      aria-label={@aria_label}
      class={@class}
      patch={@path}
    >
      {render_slot(@inner_block)}
    </.link>
    """
  end
end
