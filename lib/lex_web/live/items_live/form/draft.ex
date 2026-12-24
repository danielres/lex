defmodule LexWeb.ItemsLive.Form.Draft do
  alias Lex.Items
  alias Lex.Items.Schema
  alias LexWeb.ItemsLive, as: View

  defstruct [
    :type,
    :lookup,
    :timezone,
    choosing_type?: false,
    removals: [],
    values: %{},
    errors: %{},
    step: 0
  ]

  defp steps(form), do: Schema.form_steps(form.type, item_layout(form))
  def current_fields(form), do: Enum.at(steps(form), form.step)

  def next_step?(form) do
    case form.type[item_layout(form)] do
      nil -> false
      steps -> form.step + 1 < length(steps)
    end
  end

  def converting?(form) do
    original_type = form.values["type_id"]
    not is_nil(original_type) and original_type != form.type["id"]
  end

  defp item_layout(form) do
    if is_nil(form.values["id"]) or converting?(form), do: "create", else: "update"
  end

  def editable_field_keys(fields),
    do: for(%Schema.Field{key: key, readonly?: false} <- fields, do: key)

  def other_fields(form) do
    form.type
    |> Schema.other_fields(form.values["fields"] || %{})
    |> Map.drop(form.removals)
  end

  def switch_type(form, type) do
    values = Map.delete(form.values, "automation_state")
    other = Schema.other_fields(type, values["fields"] || %{})
    removals = Enum.filter(form.removals, &Map.has_key?(other, &1))
    %{form | type: type, values: values, removals: removals, errors: %{}, step: 0}
  end

  def remove_field(form, key) do
    if Map.has_key?(other_fields(form), key),
      do: %{form | removals: [key | form.removals]},
      else: form
  end

  def previous_step(%{step: 0} = form), do: form
  def previous_step(form), do: %{form | step: form.step - 1, errors: %{}}

  def change(form, params) do
    fields = params["fields"]

    fields =
      if is_map(fields),
        do: Map.filter(fields, fn {_key, value} -> is_binary(value) end),
        else: %{}

    previous = form.values

    values =
      form
      |> current_fields()
      |> Enum.reduce(previous, fn
        {:embed, _key}, values ->
          values

        %Schema.Field{readonly?: true}, values ->
          values

        %Schema.Field{key: "title"}, values ->
          if is_binary(params["title"]),
            do: Map.put(values, "title", params["title"]),
            else: values

        %Schema.Field{key: key}, values ->
          patch = Map.take(fields, [key])
          Map.update(values, "fields", patch, &Map.merge(&1, patch))
      end)

    %{form | values: View.Form.Automation.clear_changed_outputs(values, previous, form.type)}
  end

  def submit(form, original, types) do
    schema = validation_schema(form, original, types)
    {values, errors} = Schema.validate_item(schema, form.values)

    if next_step?(form) do
      validate_step(form, errors)
    else
      validate_submission(form, original, values, errors)
    end
  end

  defp validate_step(form, errors) do
    keys = form |> current_fields() |> editable_field_keys()
    errors = Map.take(errors, keys)
    step = if errors == %{}, do: form.step + 1, else: form.step
    {:continue, %{form | step: step, errors: errors}}
  end

  defp validate_submission(form, original, values, errors) do
    {values, errors} =
      if original && not converting?(form),
        do: update_values(original, form.values, steps(form), values, errors),
        else: {values, errors}

    if errors == %{}, do: {:ok, values}, else: {:continue, %{form | errors: errors}}
  end

  defp validation_schema(form, original, types) do
    if converting?(form) do
      source = Items.find_type_schema(types, original["type_id"])

      edits =
        form.values["fields"]
        |> Map.drop(form.removals)
        |> Map.reject(fn {key, value} -> original["fields"][key] == value end)

      Schema.conversion_schema(form.type, source, edits)
    else
      form.type
    end
  end

  defp update_values(original, draft, steps, values, errors) do
    edited_keys = steps |> List.flatten() |> editable_field_keys()

    changed_keys =
      for {key, value} <- draft["fields"], value != original["fields"][key], do: key

    keys = edited_keys ++ changed_keys
    keys = if draft["title"] != original["title"], do: ["title" | keys], else: keys

    values =
      values
      |> Map.take(["fields" | keys])
      |> Map.update!("fields", &Map.take(&1, keys))

    {values, Map.take(errors, keys)}
  end
end
