defmodule LexWeb.ItemsLive.Form.Automation do
  alias Lex.Items.Schema

  def prefill(draft, outputs, mapping, field, url) do
    applied =
      for {output, destination} <- mapping,
          value = outputs[output],
          is_binary(value) and value != "",
          Schema.item_value(draft, destination) in [nil, ""],
          into: %{},
          do: {destination, value}

    previous = get_in(draft, ["media_preview", :values]) || %{}
    preview = %{field: field, url: url, values: Map.merge(previous, applied)}

    applied
    |> Enum.reduce(draft, fn {key, value}, draft -> put_value(draft, key, value) end)
    |> Map.put("media_preview", preview)
  end

  def clear_changed_preview(%{"media_preview" => preview} = draft) do
    if String.trim(Schema.item_value(draft, preview.field) || "") == preview.url do
      draft
    else
      preview.values
      |> Enum.reduce(draft, fn {key, value}, draft ->
        if Schema.item_value(draft, key) == value, do: put_value(draft, key, ""), else: draft
      end)
      |> Map.delete("media_preview")
    end
  end

  def clear_changed_preview(draft), do: draft

  def clear_changed_location(draft, previous, type) do
    case Schema.data_fetcher(type) do
      %{"on_paste" => field, "map_outputs" => mapping} ->
        url = String.trim(Schema.item_value(draft, field) || "")
        previous_url = String.trim(Schema.item_value(previous, field) || "")

        if url != previous_url do
          mapping
          |> Map.take(["address", "resolved_url"])
          |> Map.values()
          |> Enum.reduce(draft, &put_value(&2, &1, ""))
        else
          draft
        end

      nil ->
        draft
    end
  end

  def apply_outputs(draft, outputs, mapping, timezone) do
    Enum.reduce(mapping, draft, fn {output, field}, draft ->
      case format_automation_value(outputs[output], timezone) do
        nil -> draft
        value -> put_value(draft, field, value)
      end
    end)
  end

  defp put_value(draft, "title", value), do: Map.put(draft, "title", value)

  defp put_value(draft, field, value),
    do: Map.update(draft, "fields", %{field => value}, &Map.put(&1, field, value))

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
