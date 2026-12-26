defmodule LexWeb.ItemsLive.Index do
  use LexWeb, :live_view
  use LiveDelegate, path: [:index]

  alias Lex.Items
  alias LexWeb.ItemsLive, as: View
  alias LexWeb.Router.Path

  def on_mount(_params, _session, socket) do
    socket
    |> delegate_assign(%{filter_key: nil, type_keys: nil})
    |> stream(:items, [], dom_id: &"item-#{&1["id"]}")
  end

  def ensure_loaded(%{assigns: %{index: %{type_keys: nil}}} = socket), do: load(socket, nil)
  def ensure_loaded(socket), do: socket

  def path(%{scope: scope, index: %{filter_key: nil}}), do: Path.items(scope)

  def path(assigns) do
    key = assigns.index.filter_key
    type = Items.find_type_schema(assigns.types, key)
    slug = if type, do: Items.Schema.slug(type)
    Path.items(assigns.scope, slug)
  end

  def filter(socket, slug) do
    type = if slug, do: View.Types.by_slug(socket.assigns.types)[slug]
    key = type["id"]
    index = socket.assigns.index

    cond do
      not is_nil(slug) and is_nil(key) ->
        push_patch(socket, to: Path.items(socket.assigns.scope), replace: true)

      index.type_keys != nil and index.filter_key == key ->
        socket

      true ->
        load(socket, key)
    end
  end

  def refresh_previews(socket, previous_types) do
    key = socket.assigns.index.filter_key
    old_type = Items.find_type_schema(previous_types, key)
    new_type = Items.find_type_schema(socket.assigns.types, key)

    cond do
      is_nil(key) ->
        load(socket, nil)

      is_nil(new_type) ->
        clear_filter(socket)

      old_type == new_type ->
        socket

      true ->
        socket = load(socket, key)

        if socket.assigns.index.filter_key &&
             Items.Schema.slug(old_type) != Items.Schema.slug(new_type),
           do: replace_index_url(socket),
           else: socket
    end
  end

  defp clear_filter(socket), do: socket |> load(nil) |> replace_index_url()

  defp replace_index_url(%{assigns: %{live_action: :index}} = socket),
    do: push_patch(socket, to: path(socket.assigns), replace: true)

  defp replace_index_url(socket), do: socket

  defp load(socket, key) do
    scope = socket.assigns.scope

    with {:ok, records} <- Items.list_by_type(scope, key),
         {:ok, type_keys} <- type_keys(socket, key, records) do
      if key && records == [] do
        clear_filter(socket)
      else
        socket
        |> delegate_assign(:filter_key, key)
        |> delegate_assign(:type_keys, type_keys)
        |> stream(:items, Enum.map(records, &View.to_entry/1), reset: true)
      end
    else
      {:error, _error} -> put_flash(socket, :error, "Could not load items.")
    end
  end

  defp type_keys(_socket, nil, records),
    do: {:ok, Map.new(records, &{&1.id, Items.Item.type_key(&1)})}

  defp type_keys(socket, _key, _records) do
    case socket.assigns.index.type_keys do
      nil -> Items.type_keys_by_item_id(socket.assigns.scope)
      keys -> {:ok, keys}
    end
  end

  def remove(socket, id) do
    keys = Map.delete(socket.assigns.index.type_keys || %{}, id)

    socket
    |> stream_delete(:items, %{"id" => id})
    |> update_type_keys(keys)
  end

  def upsert(socket, item) do
    index = socket.assigns.index
    key = Items.Item.type_key(item)
    keys = Map.put(index.type_keys || %{}, item.id, key)

    socket =
      cond do
        is_nil(index.filter_key) or key == index.filter_key ->
          stream_insert(socket, :items, View.to_entry(item), at: 0)

        index.type_keys[item.id] == index.filter_key ->
          stream_delete(socket, :items, %{"id" => item.id})

        true ->
          socket
      end

    update_type_keys(socket, keys)
  end

  defp update_type_keys(socket, keys) do
    key = socket.assigns.index.filter_key
    socket = delegate_assign(socket, :type_keys, keys)

    if key && not Enum.any?(keys, fn {_id, type_key} -> type_key == key end),
      do: clear_filter(socket),
      else: socket
  end

  attr :scope, :map, required: true
  attr :class, :any, default: ""
  attr :index, :map, required: true
  attr :item_stream, :any, required: true
  attr :types, :list, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <section class={@class}>
      <p :if={@index.type_keys == %{}} class="text-sm opacity-70">No items yet.</p>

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
            type={View.Types.for_item(@types, item)}
          />
        </li>
      </ul>
    </section>
    """
  end

  attr :class, :any, default: ""
  attr :index, :map, required: true
  attr :types, :list, required: true
  attr :scope, Lex.Scope, required: true

  def render_filters(assigns) do
    index = assigns.index
    counts = Enum.frequencies_by(index.type_keys || %{}, fn {_id, key} -> key end)

    filters =
      for {slug, type} <- View.Types.by_slug(assigns.types), count = counts[type["id"]] do
        active? = index.filter_key == type["id"]
        path = Path.items(assigns.scope, unless(active?, do: slug))
        %{name: type["name"], count: count, active?: active?, path: path}
      end

    assigns = assign(assigns, :filters, Enum.sort_by(filters, &String.downcase(&1.name)))

    ~H"""
    <div :if={@filters != []} class={[@class]}>
      <.link
        :for={filter <- @filters}
        patch={filter.path}
        data-testid="item-filter"
        aria-current={filter.active? && "true"}
        class={[
          "btn btn-sm small-caps pr-1 border-none",
          if(filter.active?,
            do: "btn-info",
            else: "bg-base-100/80 opacity-60 hover:opacity-100 transition"
          )
        ]}
      >
        {filter.name} <sup class="opacity-80 font-bold">{filter.count}</sup>
      </.link>
    </div>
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
        {type, value} = preview_value(field.type, value)
        {field.label, type, value}
      end

    assigns = assign(assigns, :previews, previews)

    ~H"""
    <.link
      data-testid="item-preview"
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
          :for={{label, type, value} <- @previews}
          class="shrink-[13] max-w-42 truncate text-xs opacity-60"
        >
          <View.Components.FieldValue.render label={label} type={type} value={value} />
        </span>
      </div>
      <View.Components.type_name :if={@type} name={@type["name"]} class="justify-self-end" />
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
