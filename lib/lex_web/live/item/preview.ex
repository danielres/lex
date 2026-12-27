defmodule LexWeb.Live.Item.Preview do
  use LexWeb, :html

  alias Lex.Items
  alias LexWeb.Live.Item.Components

  def to_html(%{item: item, type: type}) do
    render(%{__changed__: nil, item: item, type: type})
    |> Phoenix.HTML.Safe.to_iodata()
    |> IO.iodata_to_binary()
  end

  attr :item, :map, required: true
  attr :type, :map, required: true

  def render(assigns) do
    fields =
      if assigns.type, do: Items.Schema.presentation_fields(assigns.type, "preview"), else: []

    previews =
      for field <- fields,
          field.key != "title",
          value = Items.Schema.item_value(assigns.item, field.key),
          value != "" do
        {type, value} = preview_value(field.type, value)
        {field.label, type, value}
      end

    assigns = assign(assigns, :previews, previews)

    ~H"""
    <span class="flex flex-wrap min-w-0 items-baseline gap-x-2">
      <span class="truncate max-w-64">{@item["title"]}</span>
      <span
        :for={{label, type, value} <- @previews}
        class="shrink-[13] max-w-42 truncate text-xs opacity-60"
      >
        <Components.FieldValue.render label={label} type={type} value={value} />
      </span>
    </span>
    <Components.type_name :if={@type} name={@type["name"]} class="justify-self-end" />
    """
  end

  defp preview_value("url", value) do
    host = URI.parse(value).host || value
    {"text", String.replace_prefix(host, "www.", "")}
  end

  defp preview_value("multiline_text", value) do
    first_line = value |> String.split(["\n", "\r"], parts: 2) |> hd()
    {"text", first_line}
  end

  defp preview_value(type, value), do: {type, value}
end
