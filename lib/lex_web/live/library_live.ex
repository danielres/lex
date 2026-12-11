defmodule LexWeb.LibraryLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Lex.Library.DataFetcher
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
        item_step: 0,
        timezone: (get_connect_params(socket) || %{})["tz"] || "Etc/UTC",
        item_errors: %{},
        youtube_lookup: nil,
        type_form: nil,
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
    {:noreply, socket |> clear_youtube_lookup() |> assign(mode: :list, selected_item: nil)}
  end

  def handle_event("view", %{"id" => id}, socket) do
    case Enum.find(socket.assigns.items, &(&1["id"] == id)) do
      nil -> {:noreply, socket}
      item -> {:noreply, assign(socket, mode: :view, selected_item: item)}
    end
  end

  def handle_event("edit-item", _params, %{assigns: %{mode: :view, selected_item: item}} = socket) do
    type = find_type(types(socket.assigns), item["type_id"])
    item_values = edit_draft(item, type)

    {:noreply, open_item_form(socket, :edit_item, type, item_values)}
  end

  def handle_event("cancel-edit-item", _params, %{assigns: %{mode: :edit_item}} = socket) do
    {:noreply, socket |> clear_youtube_lookup() |> assign(mode: :view)}
  end

  def handle_event(
        "delete",
        %{"id" => id},
        %{assigns: %{mode: :view, selected_item: %{"id" => id}}} = socket
      ) do
    items = Enum.reject(socket.assigns.items, &(&1["id"] == id))

    {:noreply,
     socket
     |> assign(items: items, mode: :list, selected_item: nil)
     |> stream_delete_by_dom_id(:items, "library-item-#{id}")
     |> push_event("library:store", %{collection: "items", id: id})}
  end

  def handle_event("add-item", _params, %{assigns: %{ready?: true}} = socket) do
    [type | _] = types(socket.assigns)

    {:noreply, socket |> assign(selected_item: nil) |> open_item_form(:add_item, type, %{})}
  end

  def handle_event(
        "choose-type",
        %{"item" => %{"type_id" => id}},
        %{assigns: %{mode: :add_item}} = socket
      ) do
    case find_type(types(socket.assigns), id) do
      nil ->
        {:noreply, socket}

      type ->
        {:noreply, open_item_form(socket, :add_item, type, %{})}
    end
  end

  def handle_event("item-change", %{"item" => params}, %{assigns: %{mode: mode}} = socket)
      when mode in [:add_item, :edit_item] do
    {:noreply, merge_item_values(socket, params)}
  end

  def handle_event("item-back", _params, %{assigns: %{mode: mode, item_step: step}} = socket)
      when mode in [:add_item, :edit_item] and step > 0 do
    {:noreply, assign(socket, item_step: step - 1, item_errors: %{})}
  end

  def handle_event(
        "save-item",
        _params,
        %{assigns: %{youtube_lookup: %{status: :loading}}} = socket
      ) do
    {:noreply, socket}
  end

  def handle_event("save-item", params, %{assigns: %{mode: mode}} = socket)
      when mode in [:add_item, :edit_item] do
    socket = merge_item_values(socket, Map.get(params, "item", %{}))
    %{selected_type: type, item_step: step, item_values: draft} = socket.assigns
    {values, errors} = ItemType.validate_item(type, draft)
    steps = ItemType.form_steps(type, item_layout(mode), draft["provider"])

    if step + 1 < length(steps) do
      errors = Map.take(errors, steps |> Enum.at(step) |> editable_field_keys())

      if errors == %{},
        do: {:noreply, assign(socket, item_step: step + 1, item_errors: %{})},
        else: {:noreply, assign(socket, item_errors: errors)}
    else
      {values, errors} =
        if mode == :edit_item do
          update_values(socket.assigns.selected_item, draft, steps, values, errors)
        else
          {values, errors}
        end

      save_item(socket, type, values, errors)
    end
  end

  def handle_event("manage-types", _params, %{assigns: %{ready?: true}} = socket) do
    if Scope.space_owner?(socket.assigns.scope),
      do: {:noreply, assign(socket, mode: :types, type_form: nil, selected_type: nil)},
      else: {:noreply, socket}
  end

  def handle_event("add-type", _params, %{assigns: %{mode: :types}} = socket) do
    if Scope.space_owner?(socket.assigns.scope) do
      {:noreply, open_type_form(socket, nil, ItemType.blank_json())}
    else
      {:noreply, socket}
    end
  end

  def handle_event("view-type", %{"id" => id}, %{assigns: %{mode: :types}} = socket) do
    with true <- Scope.space_owner?(socket.assigns.scope),
         %{} = type <- find_type(types(socket.assigns), id) do
      {:noreply, assign(socket, mode: :type_view, selected_type: type)}
    else
      _other -> {:noreply, socket}
    end
  end

  def handle_event("edit-type", %{"id" => id}, %{assigns: %{mode: :types}} = socket) do
    with true <- Scope.space_owner?(socket.assigns.scope),
         %{} = type <- find_type(socket.assigns.custom_types, id) do
      {:noreply, open_type_form(socket, id, ItemType.to_json(type))}
    else
      _other -> {:noreply, socket}
    end
  end

  def handle_event(
        "type-source",
        %{"type" => %{"source" => source}},
        %{assigns: %{mode: :type_form, type_form: %{id: nil} = form}} = socket
      ) do
    case type_source_json(types(socket.assigns), source) do
      nil ->
        {:noreply, socket}

      json ->
        {:noreply, assign(socket, type_form: %{form | source: source, json: json, error: nil})}
    end
  end

  def handle_event(
        "save-type",
        %{"type" => %{"json" => json}},
        %{assigns: %{mode: :type_form, type_form: form}} = socket
      )
      when is_binary(json) do
    if Scope.space_owner?(socket.assigns.scope) do
      case ItemType.parse(json, form.id || Ecto.UUID.generate()) do
        {:ok, type} ->
          {:noreply, save_type(socket, type, form.id)}

        {:error, message} ->
          {:noreply, assign(socket, type_form: %{form | json: json, error: message})}
      end
    else
      {:noreply, socket}
    end
  end

  def handle_event("library:paste", %{"type_id" => id, "field" => field, "url" => url}, socket) do
    with true <- socket.assigns.mode in [:add_item, :edit_item],
         %{"id" => ^id, "automations" => rules} <- socket.assigns.selected_type,
         raw_url when is_binary(raw_url) <- socket.assigns.item_values["fields"][field],
         ^url <- String.trim(raw_url),
         true <- ItemType.valid_url?(url) do
      socket =
        rules
        |> Enum.filter(&(&1["on_paste"] == field))
        |> Enum.reduce(socket, &run_paste_rule(&2, &1, field, url))

      {:noreply, socket}
    else
      _other -> {:noreply, socket}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_async(
        :youtube_lookup,
        result,
        %{assigns: %{youtube_lookup: %{status: :loading} = lookup}} = socket
      ) do
    case result do
      {:ok, {:ok, %{provider: provider, values: values} = preview}} ->
        draft =
          apply_media_preview(
            socket.assigns.item_values,
            provider,
            values,
            lookup.field,
            lookup.url
          )

        status = if preview[:error], do: %{lookup | status: :failed}
        {:noreply, assign(socket, item_values: draft, youtube_lookup: status)}

      _error ->
        draft =
          apply_media_preview(
            socket.assigns.item_values,
            "youtube",
            %{},
            lookup.field,
            lookup.url
          )

        {:noreply,
         assign(socket, item_values: draft, youtube_lookup: %{lookup | status: :failed})}
    end
  end

  def handle_async(:youtube_lookup, _result, socket), do: {:noreply, socket}

  defp run_paste_rule(socket, %{"action" => action} = rule, field, url) do
    if action == "data_fetcher" and DataFetcher.youtube_url?(url) do
      socket
      |> clear_youtube_lookup()
      |> assign(youtube_lookup: %{field: field, url: url, status: :loading})
      |> start_async(:youtube_lookup, fn -> Automations.run(action, url) end)
    else
      draft = socket.assigns.item_values

      case Automations.run(action, url) do
        {:ok, %{provider: provider, values: values}} ->
          assign(socket, item_values: apply_media_preview(draft, provider, values, field, url))

        {:ok, outputs} ->
          draft =
            apply_automation_outputs(draft, outputs, rule["map_outputs"], socket.assigns.timezone)

          assign(socket, item_values: draft)

        :error ->
          socket
      end
    end
  end

  defp clear_youtube_lookup(socket) do
    socket =
      case socket.assigns.youtube_lookup do
        %{status: :loading} -> cancel_async(socket, :youtube_lookup)
        _other -> socket
      end

    assign(socket, youtube_lookup: nil)
  end

  defp open_item_form(socket, mode, type, values) do
    socket
    |> clear_youtube_lookup()
    |> assign(
      mode: mode,
      selected_type: type,
      item_values: values,
      item_errors: %{},
      item_step: 0
    )
  end

  defp edit_draft(%{"provider" => provider} = item, type) when is_binary(provider) do
    with %{"on_paste" => field} <-
           Enum.find(type["automations"], &(&1["action"] == "data_fetcher")),
         url when is_binary(url) <- item["fields"][field] do
      Map.put(item, "media_preview", %{field: field, url: String.trim(url), title: nil})
    else
      _other -> item
    end
  end

  defp edit_draft(item, _type), do: item

  defp merge_item_values(socket, params) do
    %{selected_type: type, item_step: step, item_values: draft, mode: mode} = socket.assigns

    draft =
      type
      |> ItemType.form_steps(item_layout(mode), draft["provider"])
      |> Enum.at(step)
      |> Enum.reduce(draft, fn
        %{"embed" => _key}, values ->
          values

        %{"readonly" => true}, values ->
          values

        %{"key" => "title"}, values ->
          Map.merge(values, Map.take(params, ["title"]))

        %{"key" => key}, values ->
          fields = Map.merge(values["fields"] || %{}, Map.take(params["fields"] || %{}, [key]))
          Map.put(values, "fields", fields)
      end)

    socket =
      case socket.assigns.youtube_lookup do
        %{field: field, url: url} ->
          if String.trim(draft["fields"][field] || "") == url,
            do: socket,
            else: clear_youtube_lookup(socket)

        nil ->
          socket
      end

    assign(socket, item_values: clear_changed_media(draft))
  end

  defp item_layout(:add_item), do: "create"
  defp item_layout(:edit_item), do: "update"

  defp editable_field_keys(fields),
    do: for(%{"key" => key} = field <- fields, field["readonly"] != true, do: key)

  defp update_values(original, draft, steps, values, errors) do
    edited_keys = steps |> List.flatten() |> editable_field_keys()

    changed_keys =
      for {key, value} <- draft["fields"], value != original["fields"][key], do: key

    keys = edited_keys ++ changed_keys
    keys = if draft["title"] != original["title"], do: ["title" | keys], else: keys

    values =
      values
      |> Map.take(["provider", "fields" | keys])
      |> Map.update!("fields", &Map.take(&1, keys))

    {values, Map.take(errors, keys)}
  end

  defp save_item(%{assigns: %{mode: :edit_item}} = socket, _type, values, errors)
       when errors == %{} do
    %{selected_item: original, item_values: draft, items: items} = socket.assigns
    id = original["id"]
    existing_fields = Map.take(draft["fields"], Map.keys(original["fields"]))
    values = Map.update!(values, "fields", &Map.merge(existing_fields, &1))
    item = Map.merge(original, values)
    items = Enum.map(items, fn entry -> if entry["id"] == id, do: item, else: entry end)

    {:noreply,
     socket
     |> assign(items: items, mode: :view, selected_item: item)
     |> stream_insert(:items, item)
     |> push_event("library:store", %{collection: "items", id: id, entry: item})}
  end

  defp save_item(socket, type, values, errors) when errors == %{} do
    item = Map.merge(values, %{"id" => Ecto.UUID.generate(), "type_id" => type["id"]})

    {:noreply,
     socket
     |> assign(items: [item | socket.assigns.items], mode: :list)
     |> stream_insert(:items, item, at: 0)
     |> push_event("library:store", %{collection: "items", id: item["id"], entry: item})}
  end

  defp save_item(socket, _type, _values, errors) do
    {:noreply, assign(socket, item_errors: errors)}
  end

  defp apply_media_preview(draft, provider, values, field, url) do
    preview = draft["media_preview"] || %{}
    title = values["title"]
    replace_title? = draft["title"] in [nil, "", preview[:title]]
    description = values["description"]
    replace_description? = draft["fields"]["description"] in [nil, "", preview[:description]]

    fields =
      Enum.reduce(DataFetcher.fields(provider), draft["fields"], fn %{"key" => key}, fields ->
        storage_key = DataFetcher.field_key(key)
        value = values[key]

        if is_binary(value) and fields[storage_key] in [nil, ""],
          do: Map.put(fields, storage_key, value),
          else: fields
      end)

    fields =
      if replace_description? and is_binary(description),
        do: Map.put(fields, "description", description),
        else: fields

    draft =
      Map.merge(draft, %{
        "provider" => provider,
        "fields" => fields,
        "media_preview" => %{
          field: field,
          url: url,
          title: if(replace_title?, do: title),
          description: if(replace_description?, do: description)
        }
      })

    if replace_title?, do: Map.put(draft, "title", title), else: draft
  end

  defp clear_changed_media(%{"media_preview" => preview} = draft) do
    if String.trim(draft["fields"][preview.field] || "") == preview.url do
      draft
    else
      keys = Enum.map(DataFetcher.fields(draft["provider"]), &DataFetcher.field_key(&1["key"]))
      fields = Map.drop(draft["fields"], keys)

      fields =
        if fields["description"] == preview[:description],
          do: Map.delete(fields, "description"),
          else: fields

      draft = draft |> Map.drop(["provider", "media_preview"]) |> Map.put("fields", fields)

      if draft["title"] == preview.title, do: Map.delete(draft, "title"), else: draft
    end
  end

  defp clear_changed_media(draft), do: draft

  defp apply_automation_outputs(draft, outputs, mapping, timezone) do
    Enum.reduce(mapping, draft, fn {output, field}, draft ->
      case format_automation_value(outputs[output], timezone) do
        nil -> draft
        value when field == "title" -> Map.put(draft, "title", value)
        value -> Map.update(draft, "fields", %{field => value}, &Map.put(&1, field, value))
      end
    end)
  end

  defp format_automation_value(%DateTime{} = timestamp, timezone) do
    local =
      case DateTime.shift_zone(timestamp, timezone, Tzdata.TimeZoneDatabase) do
        {:ok, local} -> local
        {:error, _reason} -> timestamp
      end

    Calendar.strftime(local, "%Y-%m-%d %H:%M:%S")
  end

  defp format_automation_value(value, _timezone) when is_binary(value) or is_number(value),
    do: to_string(value)

  defp format_automation_value(_value, _timezone), do: nil

  defp open_type_form(socket, id, json) do
    assign(socket, mode: :type_form, type_form: %{id: id, source: "", json: json, error: nil})
  end

  defp type_source_json(_types, ""), do: ItemType.blank_json()

  defp type_source_json(types, id) do
    case find_type(types, id) do
      nil -> nil
      type -> type |> Map.update!("name", &(&1 <> " copy")) |> ItemType.to_json()
    end
  end

  defp save_type(socket, type, nil) do
    types = socket.assigns.custom_types ++ [type]
    store_type(socket, type, types)
  end

  defp save_type(socket, type, id) do
    types =
      Enum.map(socket.assigns.custom_types, fn existing ->
        if existing["id"] == id, do: type, else: existing
      end)

    socket
    |> stream(:items, socket.assigns.items, reset: true)
    |> store_type(type, types)
  end

  defp store_type(socket, type, types) do
    socket
    |> assign(custom_types: types, mode: :types, type_form: nil)
    |> push_event("library:store", %{collection: "types", id: type["id"], entry: type})
  end

  defp item_value(item, "title"), do: item["title"]
  defp item_value(item, key), do: item["fields"][key]

  defp media_embed(assigns) do
    assigns = assign(assigns, :src, DataFetcher.embed_url(assigns.url))

    ~H"""
    <iframe
      :if={@src}
      allow="encrypted-media; picture-in-picture"
      allowfullscreen
      class="aspect-video w-full rounded"
      loading="lazy"
      referrerpolicy="strict-origin-when-cross-origin"
      src={@src}
      title="YouTube video"
    ></iframe>
    """
  end

  defp field_input_type("multiline_text"), do: "textarea"
  defp field_input_type("image"), do: "url"
  defp field_input_type(type), do: type

  defp field_value(%{type: "image", value: value} = assigns) when is_binary(value) do
    ~H"""
    <%= if String.starts_with?(@value, "https://") and ItemType.valid_url?(@value) do %>
      <img
        src={@value}
        alt="Video thumbnail"
        class="max-h-64 max-w-full rounded"
        loading="lazy"
        referrerpolicy="no-referrer"
      />
    <% else %>
      <span>{@value}</span>
    <% end %>
    """
  end

  defp field_value(%{type: "url", value: value} = assigns) when is_binary(value) do
    ~H"""
    <%= if ItemType.valid_url?(@value) do %>
      <a href={@value} class="clickable" target="_BLANK">
        Open <.icon name="hero-arrow-top-right-on-square-mini" class="size-4" />
      </a>
    <% else %>
      <span>{@value}</span>
    <% end %>
    """
  end

  defp field_value(%{type: "multiline_text"} = assigns) do
    ~H"""
    <span class="whitespace-pre-wrap">{@value}</span>
    """
  end

  defp field_value(assigns) do
    ~H"""
    <span>{@value}</span>
    """
  end

  defp types(assigns), do: assigns.presets ++ assigns.custom_types
  defp find_type(types, id), do: Enum.find(types, &(&1["id"] == id))
end
