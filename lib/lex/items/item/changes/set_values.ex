defmodule Lex.Items.Item.Changes.SetValues do
  use Ash.Resource.Change

  alias Lex.Items
  alias Lex.Items.{DataFetcher, Definition}

  @impl true
  def change(changeset, _options, %{actor: actor}) do
    Ash.Changeset.before_action(changeset, fn changeset ->
      preset_key = Ash.Changeset.get_attribute(changeset, :preset_key)
      item_type_id = Ash.Changeset.get_attribute(changeset, :item_type_id)

      with {:ok, type_ref} <- type_reference(preset_key, item_type_id),
           {:ok, %{} = type} <- Items.definition(type_ref, actor: actor, tenant: changeset.tenant) do
        title = Ash.Changeset.get_attribute(changeset, :title)
        previous_fields = if changeset.action_type == :update, do: changeset.data.fields

        type
        |> prepare_values(title, field_patch(changeset), previous_fields)
        |> apply_values(changeset)
      else
        _unavailable ->
          Ash.Changeset.add_error(changeset,
            field: :item_type_id,
            message: "choose a type in this space"
          )
      end
    end)
  end

  defp type_reference(preset_key, nil) when not is_nil(preset_key),
    do: {:ok, {:preset, preset_key}}

  defp type_reference(nil, item_type_id) when not is_nil(item_type_id),
    do: {:ok, {:custom, item_type_id}}

  defp type_reference(_preset_key, _item_type_id), do: :error

  defp field_patch(changeset) do
    case Ash.Changeset.fetch_change(changeset, :fields) do
      {:ok, fields} when is_map(fields) -> fields
      _unchanged -> %{}
    end
  end

  defp prepare_values(type, title, patch, previous_fields) do
    source = Definition.data_fetcher_source(type)
    retained_fields = clear_previous_outputs(previous_fields || %{}, patch, source)
    fields = Map.merge(retained_fields, patch)
    provider = provider(fields[source])

    {values, errors} =
      Definition.validate_item(type, %{
        "title" => title,
        "fields" => fields,
        "provider" => provider
      })

    keys = if is_nil(previous_fields), do: Map.keys(values["fields"]), else: Map.keys(patch)

    errors =
      errors |> Map.take(["title" | keys]) |> Map.merge(patch_errors(patch, values["fields"]))

    if errors == %{} do
      {:ok,
       %{
         title: values["title"],
         fields: Map.merge(retained_fields, Map.take(values["fields"], keys)),
         provider: provider
       }}
    else
      {:error, errors}
    end
  end

  defp apply_values({:ok, %{title: title, fields: fields, provider: provider}}, changeset) do
    changeset
    |> Ash.Changeset.change_attribute(:title, title)
    |> Ash.Changeset.change_attribute(:fields, fields)
    |> Ash.Changeset.change_attribute(:provider, provider)
  end

  defp apply_values({:error, errors}, changeset) do
    Enum.reduce(errors, changeset, fn
      {"title", message}, changeset ->
        Ash.Changeset.add_error(changeset, field: :title, message: message)

      {key, message}, changeset ->
        Ash.Changeset.add_error(changeset, field: :fields, message: "#{key}: #{message}")
    end)
  end

  defp patch_errors(patch, allowed) do
    Map.new(patch, fn
      {key, value} when is_map_key(allowed, key) and is_binary(value) -> {key, nil}
      {key, _value} when is_map_key(allowed, key) -> {key, "must be text"}
      {key, _value} -> {inspect(key), "is not a field for this item type"}
    end)
    |> Map.reject(fn {_key, error} -> is_nil(error) end)
  end

  defp clear_previous_outputs(previous, patch, source) do
    if Map.has_key?(patch, source) and patch[source] != previous[source] do
      Map.reject(previous, fn {key, _value} -> String.starts_with?(key, "data_fetcher.") end)
    else
      previous
    end
  end

  defp provider(url) when is_binary(url) do
    url = String.trim(url)
    if Definition.valid_url?(url), do: DataFetcher.provider(url)
  end

  defp provider(_url), do: nil
end
