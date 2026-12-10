defmodule LexWeb.LibraryLive.ItemType do
  @media ~S"""
  {
    "name": "Media",
    "fields": [
      {"key": "url", "label": "URL", "type": "url", "required": true},
      {"key": "description", "label": "Description", "type": "textarea"}
    ],
    "automation": {"on_paste": "url", "action": "current_datetime", "write_to": "description"}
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

  @recipe ~S"""
  {
    "name": "Recipe",
    "fields": [
      {"key": "ingredients", "label": "Ingredients", "type": "textarea", "required": true},
      {"key": "instructions", "label": "Instructions", "type": "textarea", "required": true},
      {"key": "source", "label": "Source", "type": "url"}
    ]
  }
  """

  def presets do
    for {id, json} <- [{"media", @media}, {"contact", @contact}] do
      {:ok, type} = parse(json, id)
      type
    end
  end

  def example, do: @recipe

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
    type_by_id = Map.new(types, &{&1["id"], &1})

    for %{"id" => id, "type_id" => type_id} = params <- items,
        Ecto.UUID.cast(id) == {:ok, id},
        type = type_by_id[type_id],
        {item, errors} = validate_item(type, params),
        errors == %{},
        do: Map.merge(item, %{"id" => id, "type_id" => type_id})
  end

  def restore_items(_items, _types), do: []

  defp validate(%{"name" => name, "fields" => fields} = definition, id)
       when is_binary(name) and is_list(fields) do
    name = String.trim(name)

    with true <- name != "",
         :ok <- validate_fields(fields),
         :ok <- validate_automation(definition["automation"], fields) do
      {:ok,
       %{"id" => id, "name" => name, "fields" => fields, "automation" => definition["automation"]}}
    else
      false -> {:error, "Enter a type name."}
      {:error, _message} = error -> error
    end
  end

  defp validate(_definition, _id), do: {:error, "Provide a name and a list of fields."}

  defp validate_fields(fields) do
    if Enum.all?(fields, &valid_field?/1) do
      keys = Enum.map(fields, & &1["key"])

      if Enum.uniq(keys) == keys,
        do: :ok,
        else: {:error, "Field keys must be unique."}
    else
      {:error,
       "Each field needs a key, a label, and a type (text, textarea, or url). Use true or false for required."}
    end
  end

  defp valid_field?(%{"key" => key, "label" => label, "type" => type} = field)
       when is_binary(key) and is_binary(label) and type in ~w(text textarea url) do
    Regex.match?(~r/^[a-z][a-z0-9_]*$/, key) and String.trim(label) != "" and
      is_boolean(Map.get(field, "required", false))
  end

  defp valid_field?(_field), do: false

  defp validate_automation(nil, _fields), do: :ok

  defp validate_automation(
         %{"on_paste" => source, "action" => "current_datetime", "write_to" => destination},
         fields
       ) do
    source_field = Enum.find(fields, &(&1["key"] == source))
    destination_field = Enum.find(fields, &(&1["key"] == destination))

    if source_field["type"] == "url" and destination_field["type"] in ~w(text textarea),
      do: :ok,
      else: {:error, "The automation needs a URL field and a text destination."}
  end

  defp validate_automation(_automation, _fields), do: {:error, "Unknown automation rule."}

  def validate_item(type, params) do
    fields = type["fields"]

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

    {%{"title" => title, "fields" => values}, errors}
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
