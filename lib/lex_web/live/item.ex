defmodule LexWeb.Live.Item do
  alias Lex.Items

  def to_entry(nil), do: nil

  def to_entry(item) do
    %{
      "id" => item.id,
      "type_id" => Items.Item.type_key(item),
      "title" => item.title,
      "fields" => item.fields
    }
  end
end
