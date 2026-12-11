defmodule Lex.Items.Definition do
  alias Lex.Items.DataFetcher

  @layouts ~w(create update preview view)
  @title_field %{"key" => "title", "label" => "Title", "type" => "text", "required" => true}

  def blank_json, do: to_json(%{"name" => "", "fields" => [@title_field]})

  @external_resource Path.join(__DIR__, "definition.schema.json")
  @schema @external_resource |> File.read!() |> Jason.decode!()

  def to_json(type), do: Jason.encode!(payload(type), pretty: true)

  def payload(type) do
    type
    |> Map.take(~w(name fields automations) ++ @layouts)
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
  end

  def decode(json) when is_binary(json) and byte_size(json) <= 65_536 do
    case Jason.decode(json) do
      {:ok, definition} -> {:ok, definition}
      {:error, _error} -> {:error, "Enter valid JSON."}
    end
  end

  def decode(_json), do: {:error, "A definition must be at most 64 KiB."}

  def parse(json, id) do
    with {:ok, definition} <- decode(json), do: validate(definition, id)
  end

  def validate(definition, id) do
    case Jason.encode(definition) do
      {:ok, json} when byte_size(json) <= 65_536 -> validate_schema(definition, id)
      {:ok, _json} -> {:error, "A definition must be at most 64 KiB."}
      {:error, _error} -> {:error, "Enter valid JSON."}
    end
  end

  defp validate_schema(definition, id) do
    case JSV.validate(definition, JSV.build!(@schema)) do
      {:ok, _value} -> validate_definition(definition, id)
      {:error, error} -> {:error, Exception.message(error)}
    end
  end

  defp validate_definition(%{"name" => name, "fields" => fields} = definition, id)
       when is_binary(name) and is_list(fields) do
    name = String.trim(name)
    layouts = Map.take(definition, @layouts)
    rules = Map.get(definition, "automations", [])

    with true <- name != "",
         :ok <- validate_fields(fields),
         :ok <- validate_title_field(fields),
         {:ok, automations} <- validate_automations(rules, fields),
         :ok <- validate_automation_targets(fields, automations),
         :ok <- validate_layouts(layouts, fields, automations),
         :ok <- validate_required_fields(layouts["create"], fields, automations) do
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

  defp validate_definition(_definition, _id), do: {:error, "Provide a name and a list of fields."}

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
    Regex.match?(~r/\A[a-z][a-z0-9_]*\z/, key) and String.trim(label) != "" and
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
      else: {:error, "Data Fetcher needs a URL field."}
  end

  defp validate_automation(
         %{"on_paste" => source, "action" => action, "map_outputs" => outputs},
         fields
       )
       when action in ["current_datetime", "random_string"] and is_map(outputs) and
              map_size(outputs) > 0 do
    source_field = Enum.find(fields, &(&1["key"] == source))

    field_keys = for %{"type" => type, "key" => key} <- fields, type != "url", do: key

    output = if action == "current_datetime", do: "timestamp", else: "value"

    if source_field["type"] == "url" and Map.keys(outputs) == [output] and
         Enum.all?(Map.values(outputs), &(&1 in field_keys)) do
      {:ok, %{"on_paste" => source, "action" => action, "map_outputs" => outputs}}
    else
      {:error, "The automation needs a URL field and existing output fields."}
    end
  end

  defp validate_automation(_automation, _fields), do: {:error, "Unknown automation rule."}

  def data_fetcher_source(type) do
    Enum.find_value(type["automations"], fn
      %{"action" => "data_fetcher", "on_paste" => key} -> key
      _rule -> nil
    end)
  end

  defp validate_automation_targets(fields, rules) do
    sources = for %{"action" => "data_fetcher", "on_paste" => key} <- rules, do: key
    targets = for %{"map_outputs" => outputs} <- rules, key <- Map.values(outputs), do: key
    generated? = Enum.any?(fields, &(&1["source"] == "data_fetcher"))

    cond do
      length(sources) > 1 -> {:error, "Use at most one Data Fetcher automation per type."}
      generated? and sources == [] -> {:error, "Generated fields need a Data Fetcher automation."}
      Enum.uniq(targets) != targets -> {:error, "Map each output field from a single automation."}
      true -> :ok
    end
  end

  defp validate_required_fields(steps, fields, automations) do
    mapped = for %{"map_outputs" => outputs} <- automations, key <- Map.values(outputs), do: key

    editable =
      case steps do
        nil ->
          Enum.map(fields, & &1["key"])

        steps ->
          for step <- steps, %{"field" => key} = entry <- step, entry["readonly"] != true, do: key
      end

    case Enum.find(fields, fn field ->
           field["required"] == true and
             field["key"] not in mapped and
             (field["readonly"] == true or field["key"] not in editable)
         end) do
      nil ->
        :ok

      field ->
        {:error,
         "Make #{field["key"]} editable or fill it with an automation in the create form."}
    end
  end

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
         "Check the #{layout} layout. Use declared field keys and the expected list structure. Labels must be text or false. Embeds need a data_fetcher URL field."}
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
    keys = for %{"field" => key} <- entries, do: key

    Enum.uniq(keys) == keys and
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
      nil ->
        nil

      %{"type" => type} ->
        Map.merge(field, %{"key" => DataFetcher.field_key(key), "type" => type})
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

  def item_value(item, "title"), do: item["title"]
  def item_value(item, key), do: item["fields"][key]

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
      case title do
        "" ->
          title_field = Enum.find(type["fields"], &(&1["key"] == "title"))
          Map.put(errors, "title", "#{title_field["label"]} is required.")

        value when byte_size(value) > 1_024 ->
          Map.put(errors, "title", "Use at most 1 KiB of text.")

        _other ->
          errors
      end

    {%{"title" => title, "fields" => values, "provider" => params["provider"]}, errors}
  end

  def valid_url?(url) when is_binary(url) do
    case URI.new(url) do
      {:ok, %URI{scheme: scheme, host: host}} when scheme in ~w(http https) ->
        host not in [nil, ""]

      _other ->
        false
    end
  end

  def valid_url?(_url), do: false

  defp value(params, key) when is_map(params) do
    case params[key] do
      value when is_binary(value) -> String.trim(value)
      _other -> ""
    end
  end

  defp value(_params, _key), do: ""

  defp field_error(%{"required" => true}, ""), do: "This field is required."

  defp field_error(_field, value) when byte_size(value) > 65_536,
    do: "Use at most 64 KiB of text."

  defp field_error(%{"type" => "image"}, value) when value != "" do
    unless valid_url?(value) and URI.parse(value).scheme == "https",
      do: "Enter an HTTPS image URL."
  end

  defp field_error(%{"type" => "url"}, value) when value != "" do
    unless valid_url?(value), do: "Enter an HTTP or HTTPS URL."
  end

  defp field_error(_field, _value), do: nil
end
