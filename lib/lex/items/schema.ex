defmodule Lex.Items.Schema do
  alias Lex.Items.Automations
  alias Lex.Items.Schema

  @layouts ~w(create update preview view)
  @schema_keys ~w(name fields automations) ++ @layouts
  @title_field %{"key" => "title", "label" => "Title", "type" => "text", "required" => true}

  def slug(schema), do: Utils.Slugify.generate(schema["name"])

  def blank_json, do: to_json(%{"name" => "", "fields" => [@title_field]})

  @external_resource Path.join(__DIR__, "schema/schema.json")
  @schema @external_resource |> File.read!() |> Jason.decode!()

  def to_json(type) do
    type
    |> schema_entries()
    |> Jason.OrderedObject.new()
    |> Jason.encode!(pretty: true)
  end

  def payload(type), do: Map.new(schema_entries(type))

  defp schema_entries(type) do
    for key <- @schema_keys, not is_nil(type[key]), do: {key, type[key]}
  end

  def decode(json) when is_binary(json) and byte_size(json) <= 65_536 do
    case Jason.decode(json) do
      {:ok, schema} -> {:ok, schema}
      {:error, error} -> {:error, Exception.message(error)}
    end
  end

  def decode(_json), do: {:error, "A schema must be at most 64 KiB."}

  def parse(json, id) do
    with {:ok, schema} <- decode(json), do: validate(schema, id)
  end

  def validate(schema, id) do
    case Jason.encode(schema) do
      {:ok, json} when byte_size(json) <= 65_536 -> validate_json_schema(schema, id)
      {:ok, _json} -> {:error, "A schema must be at most 64 KiB."}
      {:error, _error} -> {:error, "Enter valid JSON."}
    end
  end

  defp validate_json_schema(schema, id) do
    case JSV.validate(schema, JSV.build!(@schema)) do
      {:ok, _value} -> validate_schema(schema, id)
      {:error, error} -> {:error, Exception.message(error)}
    end
  end

  defp validate_schema(%{"name" => name, "fields" => fields} = schema, id)
       when is_binary(name) and is_list(fields) do
    name = String.trim(name)
    layouts = Map.take(schema, @layouts)
    rules = Map.get(schema, "automations", [])

    with true <- name != "",
         :ok <- validate_fields(fields),
         :ok <- validate_title_field(fields),
         {:ok, automations} <- validate_automations(rules, fields),
         :ok <- validate_automation_targets(automations),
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

  defp validate_schema(_schema, _id), do: {:error, "Provide a name and a list of fields."}

  defp validate_fields(fields) do
    if Enum.all?(fields, &valid_field?/1) do
      keys = Enum.map(fields, & &1["key"])

      case duplicate_key(keys) do
        nil -> :ok
        key -> {:error, ~s(Field key "#{key}" is declared twice.)}
      end
    else
      {:error,
       "Each field needs a key, a nonblank label, and a type (text, multiline_text, url, or image)."}
    end
  end

  defp duplicate_key(keys), do: List.first(keys -- Enum.uniq(keys))

  defp validate_title_field(fields) do
    case Enum.find(fields, &match?(%{"key" => "title"}, &1)) do
      %{"type" => "text", "required" => true} = title when not is_map_key(title, "source") ->
        :ok

      _other ->
        {:error, ~s(Declare the field "title" with "type": "text" and "required": true.)}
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

  defp valid_field_type?(field), do: field["type"] in ~w(text multiline_text url image)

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

  defp validate_automation(
         %{"on_change" => source, "action" => action, "map_outputs" => mapping} = rule,
         fields
       ) do
    field_types = Map.new(fields, &{&1["key"], &1["type"]})

    if field_types[source] == "url" do
      output_types = Automations.output_types(action)

      case Enum.find_value(
             Enum.sort(mapping),
             &mapping_error(&1, action, output_types, field_types)
           ) do
        nil -> {:ok, rule}
        error -> {:error, error}
      end
    else
      {:error, ~s(#{action} needs a declared URL field for on_change. Check "#{source}".)}
    end
  end

  defp mapping_error({output, destination}, action, output_types, field_types) do
    output_type = output_types[output]
    field_type = field_types[destination]

    cond do
      is_nil(output_type) ->
        recognized = output_types |> Map.keys() |> Enum.sort() |> Enum.join(", ")
        ~s(Output "#{output}" not recognized by #{action}. Recognized keys: #{recognized}.)

      is_nil(field_type) ->
        ~s(#{action} maps "#{output}" to unknown field "#{destination}".)

      not compatible_types?(output_type, field_type) ->
        ~s(#{action} output "#{output}" has type "#{output_type}" and cannot fill "#{destination}" of type "#{field_type}".)

      true ->
        nil
    end
  end

  defp compatible_types?(output_type, field_type) do
    output_type == field_type or
      (output_type in ~w(text multiline_text) and field_type in ~w(text multiline_text))
  end

  def data_fetcher(type), do: Enum.find(type["automations"], &(&1["action"] == "data_fetcher"))

  def data_fetcher_source(type), do: data_fetcher(type)["on_change"]

  def embed_url(type, item, key) do
    resolved_key = data_fetcher(type)["map_outputs"]["resolved_url"]

    case item_value(item, resolved_key) do
      url when is_binary(url) and url != "" -> url
      _other -> item_value(item, key)
    end
  end

  defp validate_automation_targets(rules) do
    sources = for %{"action" => "data_fetcher", "on_change" => key} <- rules, do: key
    targets = for %{"map_outputs" => outputs} <- rules, key <- Map.values(outputs), do: key

    cond do
      length(sources) > 1 -> {:error, "Use at most one Data Fetcher automation per type."}
      Enum.uniq(targets) != targets -> {:error, "Map each output field from a single automation."}
      true -> :ok
    end
  end

  defp validate_required_fields(steps, fields, automations) do
    mapped =
      for %{"action" => action, "map_outputs" => outputs} <- automations,
          action != "data_fetcher",
          key <- Map.values(outputs),
          do: key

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
    field_keys = MapSet.new(fields, & &1["key"])
    media_source = data_fetcher_source(%{"automations" => automations})

    Enum.find_value(@layouts, :ok, fn layout ->
      steps = if layout in ~w(create update), do: layouts[layout], else: [layouts[layout]]

      steps
      |> List.wrap()
      |> Enum.with_index(1)
      |> Enum.find_value(fn {entries, step} ->
        location = if layout in ~w(create update), do: "#{layout} step #{step}", else: layout
        layout_error(entries || [], field_keys, media_source, location)
      end)
    end)
  end

  defp layout_error(entries, field_keys, media_source, location) do
    keys = for %{"field" => key} <- entries, do: key

    if key = duplicate_key(keys) do
      {:error, ~s(#{location} lists field "#{key}" twice.)}
    else
      Enum.find_value(entries, &entry_error(&1, field_keys, media_source, location))
    end
  end

  defp entry_error(%{"embed" => %{"from" => key}}, _fields, media_source, location) do
    if key != media_source do
      {:error, ~s(#{location} embeds "#{key}", which must be the Data Fetcher URL field.)}
    end
  end

  defp entry_error(%{"field" => key} = entry, field_keys, _media_source, location) do
    cond do
      not MapSet.member?(field_keys, key) ->
        {:error, ~s(#{location} references unknown field "#{key}".)}

      not valid_layout_label?(Map.fetch(entry, "label")) ->
        {:error, ~s(#{location} label for "#{key}" must be nonblank text or false.)}

      true ->
        nil
    end
  end

  defp valid_layout_label?(:error), do: true
  defp valid_layout_label?({:ok, false}), do: true
  defp valid_layout_label?({:ok, label}) when is_binary(label), do: String.trim(label) != ""
  defp valid_layout_label?(_label), do: false

  def form_steps(type, layout) when layout in ~w(create update) do
    fields = type["fields"]
    by_key = Map.new(fields, &{&1["key"], &1})
    steps = type[layout] || [default_entries(fields)]

    Enum.map(steps, &resolve_entries(&1, by_key))
  end

  def presentation_fields(type, layout) when layout in ~w(preview view) do
    fields = type["fields"]
    by_key = Map.new(fields, &{&1["key"], &1})

    entries =
      case type[layout] do
        nil when layout == "preview" -> [%{"field" => "title"}]
        nil -> default_entries(fields)
        entries -> entries
      end

    presentation = resolve_entries(entries, by_key)

    if layout == "view",
      do: Enum.reject(presentation, &match?(%Schema.Field{key: "title"}, &1)),
      else: presentation
  end

  defp default_entries(fields), do: Enum.map(fields, &%{"field" => &1["key"]})

  defp resolve_entries(entries, fields) do
    Enum.map(entries, &resolve_entry(&1, fields))
  end

  defp resolve_entry(%{"embed" => %{"from" => key}}, _fields), do: {:embed, key}

  defp resolve_entry(%{"field" => key} = entry, fields) do
    Schema.Field.resolve(Map.fetch!(fields, key), entry)
  end

  def other_fields(schema, fields) do
    declared_keys = Enum.map(schema["fields"], & &1["key"])
    Map.drop(fields, declared_keys)
  end

  def conversion_schema(destination, nil, _edits), do: destination

  def conversion_schema(destination, source, edits) do
    other = other_fields(destination, edits)
    retained = Enum.filter(source["fields"], &Map.has_key?(other, &1["key"]))
    Map.update!(destination, "fields", &(&1 ++ retained))
  end

  def item_value(item, "title"), do: item["title"]
  def item_value(item, key), do: item["fields"][key]

  def validate_item(type, params) do
    fields = without_title(type["fields"])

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

    {%{"title" => title, "fields" => values}, errors}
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
