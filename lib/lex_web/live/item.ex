defmodule LexWeb.Live.Item do
  alias Lex.Items

  def load(id, scope) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         {:ok, %Items.Item{} = item} <- Ash.get(Items.Item, id, scope: scope),
         {:ok, type} <- Items.schema(Items.Item.type_key(item), scope: scope) do
      {:ok, %{item: to_entry(item), type: type}}
    else
      _ -> :unavailable
    end
  end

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
