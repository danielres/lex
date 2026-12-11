defmodule LexWeb.LibraryLive.Items.Form.Automation do
  alias Lex.Library.DataFetcher

  def restore_preview(%{"provider" => provider} = item, type) when is_binary(provider) do
    with %{"on_paste" => field} <-
           Enum.find(type["automations"], &(&1["action"] == "data_fetcher")),
         url when is_binary(url) <- item["fields"][field] do
      Map.put(item, "media_preview", %{field: field, url: String.trim(url), title: nil})
    else
      _other -> item
    end
  end

  def restore_preview(item, _type), do: item

  def apply_preview(draft, provider, values, field, url) do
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

  def clear_changed_preview(%{"media_preview" => preview} = draft) do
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

  def clear_changed_preview(draft), do: draft

  def apply_outputs(draft, outputs, mapping, timezone) do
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
end
