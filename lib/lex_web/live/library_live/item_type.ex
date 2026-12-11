defmodule LexWeb.LibraryLive.ItemType do
  alias Lex.Library.DataFetcher

  @layouts ~w(create update preview view)
  @title_field %{"key" => "title", "label" => "Title", "type" => "text", "required" => true}

  @media ~S"""
  {
    "name": "Media",
    "automations": [{"on_paste": "url", "action": "data_fetcher"}],
    "fields": [
      {"key": "title", "label": "Title", "type": "text", "required": true},
      {"key": "thumbnail", "label": "Thumbnail", "source": "data_fetcher", "readonly": true},
      {"key": "url", "label": "URL", "type": "url", "required": true, "placeholder": "Paste URL (YouTube, Google Maps, ...)"},
      {"key": "address", "label": "Address", "source": "data_fetcher"},
      {"key": "channel", "label": "Channel", "source": "data_fetcher"},
      {"key": "artist", "label": "Artist", "source": "data_fetcher"},
      {"key": "duration", "label": "Duration", "source": "data_fetcher"},
      {"key": "description", "label": "Description", "type": "multiline_text"}
    ],
    "create": [
      [
        {"field": "url"},
        {"field": "title", "readonly": true},
        {"field": "duration", "readonly": true}
      ],
      [
        {"field": "url", "readonly": true},
        {"field": "thumbnail"},
        {"field": "title"},
        {"field": "address"},
        {"field": "channel"},
        {"field": "description"},
        {"field": "artist"},
        {"field": "duration"}
      ]
    ],
    "view": [
      {"field": "title"},
      {"embed": {"source": "data_fetcher", "from": "url"}},
      {"field": "url", "label": false},
      {"field": "address"},
      {"field": "channel"},
      {"field": "artist"},
      {"field": "duration"},
      {"field": "description"}
    ]
  }
  """

  @video ~S"""
  {
    "name": "Video",
    "automations": [{"on_paste": "url", "action": "data_fetcher"}],
    "fields": [
      {"key": "title", "label": "Title", "type": "text", "required": true},
      {
        "key": "url",
        "label": "URL",
        "type": "url",
        "required": true,
        "placeholder": "Paste a video URL (YouTube)"
      },
      {"key": "description", "label": "Description", "type": "multiline_text"},
      {"key": "channel", "label": "Channel", "source": "data_fetcher"},
      {"key": "artist", "label": "Artist", "source": "data_fetcher"},
      {"key": "duration", "label": "Duration", "source": "data_fetcher"},
      {"key": "thumbnail", "label": "Thumbnail", "source": "data_fetcher", "readonly": true}
    ],
    "create": [
      [
        {"field": "url"},
        {"field": "title", "readonly": true},
        {"field": "duration", "readonly": true}
      ],
      [
        {"field": "url", "readonly": true},
        {"field": "title"},
        {"field": "duration"},
        {"field": "artist"},
        {"field": "channel"},
        {"field": "description"},
        {"field": "thumbnail"}
      ]
    ],
    "update": [
      [
        {"field": "title"},
        {"field": "url"},
        {"field": "artist"},
        {"field": "duration"},
        {"field": "channel"},
        {"field": "description"},
        {"field": "thumbnail"}
      ]
    ],
    "preview": [
      {"field": "title"},
      {"field": "duration"}
    ],
    "view": [
      {"field": "title"},
      {"embed": {"source": "data_fetcher", "from": "url"}},
      {"field": "description"},
      {"field": "artist"},
      {"field": "duration"},
      {"field": "channel"},
      {"field": "url"},
      {"field": "thumbnail"}
    ]
  }
  """

  @contact ~S"""
  {
    "name": "Contact",
    "fields": [
      {"key": "title", "label": "Name", "type": "text", "required": true},
      {"key": "address", "label": "Address", "type": "multiline_text"},
      {"key": "email", "label": "Email", "type": "text"},
      {"key": "phone", "label": "Phone", "type": "text"}
    ]
  }
  """

  def presets do
    for {id, json} <- [{"media", @media}, {"video", @video}, {"contact", @contact}] do
      {:ok, type} = parse(json, id)
      type
    end
  end

  def blank_json, do: to_json(%{"name" => "", "fields" => [@title_field]})

  def to_json(type) do
    type
    |> Map.take(~w(name fields automations) ++ @layouts)
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
    |> Jason.encode!(pretty: true)
  end

  def parse(json, id) do
    case Jason.decode(json) do
      {:ok, definition} -> validate(definition, id)
      {:error, _error} -> {:error, "Enter valid JSON."}
    end
  end

  def restore_types(types) when is_list(types) do
    for %{"id" => id} = definition <- types,
        Ecto.UUID.cast(id) == {:ok, id},
        {:ok, type} <- [validate(restore_title_field(definition), id)],
        do: type
  end

  def restore_types(_types), do: []

  defp restore_title_field(%{"fields" => fields} = definition) when is_list(fields) do
    case validate_title_field(fields) do
      :ok -> definition
      {:error, _message} -> Map.put(definition, "fields", [@title_field | without_title(fields)])
    end
  end

  defp restore_title_field(definition), do: definition

  def restore_items(items, types) when is_list(items) do
    type_ids = MapSet.new(types, & &1["id"])

    for %{"id" => id, "type_id" => type_id, "title" => title, "fields" => fields} = item <- items,
        Ecto.UUID.cast(id) == {:ok, id},
        MapSet.member?(type_ids, type_id),
        is_binary(title) and is_map(fields),
        do: item
  end

  def restore_items(_items, _types), do: []

  defp validate(%{"name" => name, "fields" => fields} = definition, id)
       when is_binary(name) and is_list(fields) do
    name = String.trim(name)
    fields = Enum.map(fields, &normalize_field/1)

    {fields, create} = create_layout(definition, fields)

    layouts = definition |> Map.take(@layouts) |> Map.put("create", create)
    rules = Map.get(definition, "automations", [])

    with true <- name != "",
         :ok <- validate_fields(fields),
         :ok <- validate_title_field(fields),
         {:ok, automations} <- validate_automations(rules, fields),
         :ok <- validate_layouts(layouts, fields, automations) do
      {:ok,
       Map.merge(layouts, %{
         "id" => id,
         "name" => name,
         "fields" => fields,
         "automations" => automations
       })}
    else
      false -> {:error, "Enter a type name."}
      {:error, _message} = error -> error
    end
  end

  defp validate(_definition, _id), do: {:error, "Provide a name and a list of fields."}

  defp normalize_field(%{"type" => "textarea"} = field), do: %{field | "type" => "multiline_text"}
  defp normalize_field(field), do: field

  defp create_layout(%{"create" => create}, fields), do: {fields, create}

  defp create_layout(definition, fields) do
    {fields, steps} = normalize_step_sources(fields, definition["steps"])
    by_key = Map.new(fields, &{&1["key"], &1})
    {fields, if(valid_layout?("create", steps, by_key, MapSet.new()), do: steps)}
  end

  defp normalize_step_sources(fields, steps) when is_list(steps) do
    keys = MapSet.new(fields, & &1["key"])

    sourced =
      for step <- steps,
          is_list(step),
          %{"field" => key, "source" => "data_fetcher"} <- step,
          is_binary(key) and not MapSet.member?(keys, key),
          do: %{"key" => key, "label" => String.capitalize(key), "source" => "data_fetcher"}

    steps =
      Enum.map(steps, fn
        step when is_list(step) ->
          Enum.map(step, fn
            %{"source" => "data_fetcher"} = entry -> Map.delete(entry, "source")
            entry -> entry
          end)

        step ->
          step
      end)

    {fields ++ Enum.uniq_by(sourced, & &1["key"]), steps}
  end

  defp normalize_step_sources(fields, steps), do: {fields, steps}

  defp validate_fields(fields) do
    if Enum.all?(fields, &valid_field?/1) do
      keys = Enum.map(fields, & &1["key"])

      if Enum.uniq(keys) == keys,
        do: :ok,
        else: {:error, "Field keys must be unique."}
    else
      {:error,
       "Each field needs a key, a label, and a type (text, multiline_text, or url) or the data_fetcher source. Use true or false for required and text for placeholder."}
    end
  end

  defp validate_title_field(fields) do
    case Enum.find(fields, &match?(%{"key" => "title"}, &1)) do
      %{"type" => "text", "required" => true} = title when not is_map_key(title, "source") ->
        :ok

      _other ->
        {:error, ~s(Include a required text field with the key "title".)}
    end
  end

  defp without_title(fields), do: Enum.reject(fields, &match?(%{"key" => "title"}, &1))

  defp valid_field?(%{"key" => key, "label" => label} = field)
       when is_binary(key) and is_binary(label) do
    Regex.match?(~r/^[a-z][a-z0-9_]*$/, key) and String.trim(label) != "" and
      valid_field_type?(field) and is_boolean(Map.get(field, "required", false)) and
      is_binary(Map.get(field, "placeholder", ""))
  end

  defp valid_field?(_field), do: false

  defp valid_field_type?(%{"source" => "data_fetcher"}), do: true
  defp valid_field_type?(field), do: field["type"] in ~w(text multiline_text url)

  defp validate_automations(rules, fields) when is_list(rules) do
    rules
    |> Enum.reduce_while({:ok, []}, fn rule, {:ok, valid} ->
      case validate_automation(rule, fields) do
        {:ok, rule} -> {:cont, {:ok, [rule | valid]}}
        {:error, _message} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, rules} -> {:ok, Enum.reverse(rules)}
      {:error, _message} = error -> error
    end
  end

  defp validate_automations(_rules, _fields), do: {:error, "Provide an array of automations."}

  defp validate_automation(%{"on_paste" => source, "action" => "data_fetcher"}, fields) do
    if Enum.any?(fields, &(&1["key"] == source and &1["type"] == "url")),
      do: {:ok, %{"on_paste" => source, "action" => "data_fetcher"}},
      else: {:error, "Auto Media needs a URL field."}
  end

  defp validate_automation(
         %{"on_paste" => source, "action" => action, "map_outputs" => outputs},
         fields
       )
       when action in ["current_datetime", "random_string"] and is_map(outputs) and
              map_size(outputs) > 0 do
    source_field = Enum.find(fields, &(&1["key"] == source))

    field_keys = for field <- fields, field["source"] != "data_fetcher", do: field["key"]

    if source_field["type"] == "url" and Enum.all?(Map.values(outputs), &(&1 in field_keys)) do
      {:ok, %{"on_paste" => source, "action" => action, "map_outputs" => outputs}}
    else
      {:error, "The automation needs a URL field and existing output fields."}
    end
  end

  defp validate_automation(
         %{"action" => "current_datetime", "write_to" => destination} = automation,
         fields
       )
       when not is_map_key(automation, "map_outputs") do
    validate_automation(Map.put(automation, "map_outputs", %{"timestamp" => destination}), fields)
  end

  defp validate_automation(_automation, _fields), do: {:error, "Unknown automation rule."}

  defp validate_layouts(layouts, fields, automations) do
    by_key = Map.new(fields, &{&1["key"], &1})

    media_sources =
      for %{"action" => "data_fetcher", "on_paste" => key} <- automations,
          into: MapSet.new(),
          do: key

    case Enum.find(@layouts, &(not valid_layout?(&1, layouts[&1], by_key, media_sources))) do
      nil ->
        :ok

      layout ->
        {:error,
         "Check the #{layout} layout. Use declared field keys and the expected list structure. Labels must be text or false. Embeds need an data_fetcher URL field."}
    end
  end

  defp valid_layout?(_layout, nil, _fields, _media_sources), do: true

  defp valid_layout?(layout, [_ | _] = steps, fields, media_sources)
       when layout in ~w(create update) do
    Enum.all?(steps, fn step -> step != [] and valid_entries?(step, fields, media_sources) end)
  end

  defp valid_layout?("view", entries, fields, media_sources),
    do: valid_entries?(entries, fields, media_sources)

  defp valid_layout?("preview", entries, fields, _media_sources),
    do: valid_entries?(entries, fields, MapSet.new())

  defp valid_layout?(_layout, _entries, _fields, _media_sources), do: false

  defp valid_entries?(entries, fields, media_sources) when is_list(entries) do
    Enum.all?(entries, fn
      %{"embed" => %{"source" => "data_fetcher", "from" => key}} ->
        MapSet.member?(media_sources, key)

      %{"embed" => _embed} ->
        false

      %{"field" => key} = entry ->
        Map.has_key?(fields, key) and is_boolean(Map.get(entry, "readonly", false)) and
          valid_layout_label?(Map.fetch(entry, "label"))

      _other ->
        false
    end)
  end

  defp valid_entries?(_entries, _fields, _media_sources), do: false

  defp valid_layout_label?(:error), do: true
  defp valid_layout_label?({:ok, false}), do: true
  defp valid_layout_label?({:ok, label}) when is_binary(label), do: String.trim(label) != ""
  defp valid_layout_label?(_label), do: false

  def form_steps(type, layout, provider) when layout in ~w(create update) do
    fields = type["fields"]
    media_fields = provider_fields(provider)

    case type[layout] do
      nil ->
        [resolve_fields(fields, media_fields)]

      steps ->
        by_key = Map.new(fields, &{&1["key"], &1})
        Enum.map(steps, &resolve_entries(&1, by_key, media_fields))
    end
  end

  def presentation_fields(type, layout, provider) when layout in ~w(preview view) do
    fields = type["fields"]
    media_fields = provider_fields(provider)

    case type[layout] do
      nil when layout == "preview" ->
        Enum.filter(fields, &(&1["key"] == "title"))

      nil ->
        title = Enum.find(fields, &(&1["key"] == "title"))
        [title | detail_fields(type, provider)]

      entries ->
        resolve_entries(entries, Map.new(fields, &{&1["key"], &1}), media_fields)
    end
  end

  defp resolve_entries(entries, fields, media_fields) do
    for entry <- entries, resolved = resolve_entry(entry, fields, media_fields), do: resolved
  end

  defp resolve_entry(%{"embed" => _key} = entry, _fields, _media_fields), do: entry

  defp resolve_entry(%{"field" => key} = entry, fields, media_fields) do
    case resolve_field(fields[key], media_fields) do
      nil ->
        nil

      field ->
        label = entry["label"]

        Map.merge(field, %{
          "label" => if(is_binary(label), do: label, else: field["label"]),
          "label_override" => label,
          "readonly" => field["readonly"] == true or entry["readonly"] == true
        })
    end
  end

  defp resolve_field(%{"source" => "data_fetcher", "key" => key} = field, media_fields) do
    case media_fields[key] do
      nil -> nil
      %{"type" => type} -> Map.merge(field, %{"key" => DataFetcher.field_key(key), "type" => type})
    end
  end

  defp resolve_field(field, _media_fields), do: field

  def detail_fields(type, provider) do
    resolve_fields(without_title(type["fields"]), provider_fields(provider))
  end

  defp resolve_fields(fields, media_fields) do
    for field <- fields, resolved = resolve_field(field, media_fields), do: resolved
  end

  defp provider_fields(provider), do: Map.new(DataFetcher.fields(provider), &{&1["key"], &1})

  def validate_item(type, params) do
    fields = detail_fields(type, params["provider"])

    values =
      Map.new(fields, fn field ->
        key = field["key"]
        {key, value(params["fields"], key)}
      end)

    title = value(params, "title")

    errors =
      for field <- fields,
          error = field_error(field, values[field["key"]]),
          into: %{},
          do: {field["key"], error}

    errors =
      if title == "" do
        title_field = Enum.find(type["fields"], &(&1["key"] == "title"))
        Map.put(errors, "title", "#{title_field["label"]} is required.")
      else
        errors
      end

    {%{"title" => title, "fields" => values, "provider" => params["provider"]}, errors}
  end

  def valid_url?(url) do
    case URI.new(url) do
      {:ok, %URI{scheme: scheme, host: host}} when scheme in ~w(http https) ->
        host not in [nil, ""]

      _other ->
        false
    end
  end

  defp value(params, key) when is_map(params) do
    case params[key] do
      value when is_binary(value) -> String.trim(value)
      _other -> ""
    end
  end

  defp value(_params, _key), do: ""

  defp field_error(%{"required" => true}, ""), do: "This field is required."

  defp field_error(%{"type" => "url"}, value) when value != "" do
    unless valid_url?(value), do: "Enter an HTTP or HTTPS URL."
  end

  defp field_error(_field, _value), do: nil
end
