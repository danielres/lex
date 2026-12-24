defmodule LexWeb.ItemsLive.Form.Automation do
  alias Lex.Items.Automations
  alias Lex.Items.Schema

  def apply_outputs(draft, result, mapping, timezone, mode) do
    Enum.reduce(mapping, draft, fn {output, field}, draft ->
      value = format_automation_value(result.values[output], timezone)
      current = Schema.item_value(draft, field)

      cond do
        value in [nil, ""] ->
          draft

        mode == :prefill and current not in [nil, ""] ->
          draft

        true ->
          generated = %{
            value: value,
            attribution: result.attributions[output],
            prefilled?: mode == :prefill
          }

          draft
          |> put_value(field, value)
          |> Map.update("automation_state", %{field => generated}, &Map.put(&1, field, generated))
      end
    end)
  end

  def attribution(draft, field), do: get_in(draft, ["automation_state", field, :attribution])

  def changed_urls(previous, draft) do
    for %{"on_change" => field} <- draft.type["automations"],
        url = source_url(draft.values, field),
        url != source_url(previous.values, field),
        Schema.valid_url?(url),
        uniq: true,
        do: {field, url}
  end

  defp source_url(values, field), do: String.trim(Schema.item_value(values, field) || "")

  def clear_changed_outputs(draft, previous, type) do
    Enum.reduce(type["automations"], draft, fn rule, draft ->
      source = rule["on_change"]
      url = source_url(draft, source)
      previous_url = source_url(previous, source)

      if url == previous_url, do: draft, else: clear_outputs(draft, rule)
    end)
  end

  defp clear_outputs(draft, rule) do
    dependent = Automations.dependent_outputs(rule["action"])

    Enum.reduce(rule["map_outputs"], draft, fn {output, field}, draft ->
      generated = get_in(draft, ["automation_state", field])

      unchanged_prefill? =
        generated && generated.prefilled? && Schema.item_value(draft, field) == generated.value

      draft =
        if field != rule["on_change"] and (output in dependent || unchanged_prefill?),
          do: put_value(draft, field, ""),
          else: draft

      if generated,
        do: Map.update!(draft, "automation_state", &Map.delete(&1, field)),
        else: draft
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
