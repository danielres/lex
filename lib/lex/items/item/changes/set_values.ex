defmodule Lex.Items.Item.Changes.SetValues do
  use Ash.Resource.Change

  alias Lex.Items
  alias Lex.Items.{DataFetcher, Schema}

  @impl true
  def change(changeset, _options, %{actor: actor}) do
    changeset
    |> select_type()
    |> Ash.Changeset.before_action(fn changeset ->
      preset_key = Ash.Changeset.get_attribute(changeset, :preset_key)
      item_type_id = Ash.Changeset.get_attribute(changeset, :item_type_id)

      opts = [actor: actor, tenant: changeset.tenant]

      with {:ok, type_ref} <- type_reference(preset_key, item_type_id),
           {:ok, %{} = type} <- Items.schema(type_ref, opts) do
        set_values(changeset, type, opts)
      else
        _unavailable ->
          Ash.Changeset.add_error(changeset,
            field: :item_type_id,
            message: "choose a type in this space"
          )
      end
    end)
  end

  defp select_type(changeset) do
    case Ash.Changeset.get_argument(changeset, :type_key) do
      nil ->
        changeset

      key ->
        preset? = not is_nil(Schema.Presets.fetch(key))

        changeset
        |> Ash.Changeset.change_attribute(:preset_key, if(preset?, do: key))
        |> Ash.Changeset.change_attribute(:item_type_id, unless(preset?, do: key))
    end
  end

  defp set_values(changeset, type, opts) do
    previous = changeset.data.fields || %{}
    removals = Ash.Changeset.get_argument(changeset, :remove_fields) || []
    other_fields = Schema.other_fields(type, previous)

    converting? =
      changeset.action_type == :update and type["id"] != Items.Item.type_key(changeset.data)

    selecting_type? = changeset.action_type == :create or converting?

    cond do
      selecting_type? and Items.TypeVisibility.unlisted?(type["id"], opts) ->
        Ash.Changeset.add_error(changeset, field: :item_type_id, message: "choose a listed type")

      not Enum.all?(removals, &Map.has_key?(other_fields, &1)) ->
        Ash.Changeset.add_error(changeset,
          field: :remove_fields,
          message: "only other fields can be removed"
        )

      true ->
        title = Ash.Changeset.get_attribute(changeset, :title)
        retained = Map.drop(previous, removals)

        patch = Map.drop(field_patch(changeset), removals)

        type =
          if converting?, do: conversion_schema(type, changeset.data, patch, opts), else: type

        type
        |> prepare_values(title, patch, retained, selecting_type?)
        |> apply_values(changeset)
    end
  end

  defp conversion_schema(destination, item, patch, opts) do
    case Items.schema(Items.Item.type_key(item), opts) do
      {:ok, %{} = source} -> Schema.conversion_schema(destination, source, patch)
      _unavailable -> destination
    end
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

  defp prepare_values(type, title, patch, retained_fields, validate_all?) do
    source = Schema.data_fetcher_source(type)
    fields = Map.merge(retained_fields, patch)
    provider = provider(fields[source])

    {values, errors} =
      Schema.validate_item(type, %{
        "title" => title,
        "fields" => fields
      })

    keys = if validate_all?, do: Map.keys(values["fields"]), else: Map.keys(patch)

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

  defp provider(url) when is_binary(url) do
    url = String.trim(url)
    if Schema.valid_url?(url), do: DataFetcher.provider(url)
  end

  defp provider(_url), do: nil
end
