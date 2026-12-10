defmodule LexWeb.LibraryLive.ItemType do
  alias Lex.Library.AutoMedia

  @media ~S"""
  {
    "name": "Media",
    "fields": [
      {"key": "url", "label": "URL", "type": "url", "required": true},
      {"key": "description", "label": "Description", "type": "multiline_text"},
      {"key": "notes", "label": "Notes", "type": "multiline_text"}
    ],
    "steps": [
      [{"field": "url"}, {"field": "title", "readonly": true}],
      [
        {"field": "title"},
        {"field": "channel", "source": "auto_media"},
        {"field": "artist", "source": "auto_media"},
        {"field": "notes"},
        {"field": "duration", "source": "auto_media"},
        {"field": "address", "source": "auto_media"},
        {"field": "description"},
        {"field": "url", "readonly": true}
      ]
    ],
    "automations": [{"on_paste": "url", "action": "auto_media"}]
  }
  """

  @contact ~S"""
  {
    "name": "Contact",
    "fields": [
      {"key": "email", "label": "Email", "type": "text"},
      {"key": "phone", "label": "Phone", "type": "text"}
    ]
  }
  """

  def presets do
    for {id, json} <- [{"media", @media}, {"contact", @contact}] do
      {:ok, type} = parse(json, id)
      type
    end
  end

  def blank_json, do: to_json(%{"name" => "", "fields" => []})

  def to_json(type) do
    type
    |> Map.take(~w(name fields steps automations))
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
        {:ok, type} <- [validate(definition, id)],
        do: type
  end

  def restore_types(_types), do: []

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
    rules = Map.get(definition, "automations", [])

    with true <- name != "",
         :ok <- validate_fields(fields),
         {:ok, automations} <- validate_automations(rules, fields) do
      {:ok,
       %{
         "id" => id,
         "name" => name,
         "fields" => fields,
         "steps" => definition["steps"],
         "automations" => automations
       }}
    else
      false -> {:error, "Enter a type name."}
      {:error, _message} = error -> error
    end
  end

  defp validate(_definition, _id), do: {:error, "Provide a name and a list of fields."}

  defp normalize_field(%{"type" => "textarea"} = field), do: %{field | "type" => "multiline_text"}
  defp normalize_field(field), do: field

  defp validate_fields(fields) do
    if Enum.all?(fields, &valid_field?/1) do
      keys = Enum.map(fields, & &1["key"])

      if Enum.uniq(keys) == keys,
        do: :ok,
        else: {:error, "Field keys must be unique."}
    else
      {:error,
       "Each field needs a key, a label, and a type (text, multiline_text, or url). Use true or false for required."}
    end
  end

  defp valid_field?(%{"key" => key, "label" => label, "type" => type} = field)
       when is_binary(key) and is_binary(label) and type in ~w(text multiline_text url) do
    Regex.match?(~r/^[a-z][a-z0-9_]*$/, key) and String.trim(label) != "" and
      is_boolean(Map.get(field, "required", false))
  end

  defp valid_field?(_field), do: false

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

  defp validate_automation(%{"on_paste" => source, "action" => "auto_media"}, fields) do
    if Enum.any?(fields, &(&1["key"] == source and &1["type"] == "url")),
      do: {:ok, %{"on_paste" => source, "action" => "auto_media"}},
      else: {:error, "Auto Media needs a URL field."}
  end

  defp validate_automation(
         %{"on_paste" => source, "action" => action, "map_outputs" => outputs},
         fields
       )
       when action in ["current_datetime", "random_string"] and is_map(outputs) and
              map_size(outputs) > 0 do
    source_field = Enum.find(fields, &(&1["key"] == source))
    field_keys = ["title" | Enum.map(fields, & &1["key"])]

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

  def form_steps(type, provider) do
    title = %{
      "key" => "title",
      "label" => "Title",
      "type" => "text",
      "required" => true,
      "builtin" => true
    }

    fields = [title | type["fields"]]
    fields_by_key = Map.new(Enum.reverse(fields), &{&1["key"], &1})
    media_fields = Map.new(AutoMedia.fields(provider), &{&1["key"], &1})

    case type["steps"] do
      [_ | _] = steps ->
        steps = Enum.map(steps, &resolve_step(&1, fields_by_key, media_fields))
        if Enum.all?(steps, &is_list/1), do: steps, else: [fields]

      _other ->
        [fields]
    end
  end

  defp resolve_step(step, fields, media_fields) when is_list(step) do
    resolved =
      for %{"field" => key} = entry <- step,
          field = resolve_field(entry["source"], key, fields, media_fields),
          do: Map.put(field, "readonly", field["readonly"] == true or entry["readonly"] == true)

    if resolved != [] or Enum.any?(step, &match?(%{"source" => "auto_media"}, &1)), do: resolved
  end

  defp resolve_step(_step, _fields, _media_fields), do: nil

  defp resolve_field(nil, key, fields, _media_fields), do: fields[key]

  defp resolve_field("auto_media", key, _fields, media_fields) do
    case media_fields[key] do
      nil -> nil
      field -> Map.merge(field, %{"key" => AutoMedia.field_key(key), "source" => "auto_media"})
    end
  end

  defp resolve_field(_source, _key, _fields, _media_fields), do: nil

  def detail_fields(type, provider), do: type["fields"] ++ media_fields(type, provider)

  defp media_fields(type, provider) do
    type
    |> form_steps(provider)
    |> List.flatten()
    |> Enum.filter(&(&1["source"] == "auto_media"))
    |> Enum.uniq_by(& &1["key"])
  end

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

    errors = if title == "", do: Map.put(errors, :title, "Title is required."), else: errors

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
