defmodule Lex.Items do
  use Ash.Domain

  alias Lex.Accounts.Membership.Access
  alias Lex.Items.{Item, ItemType}
  alias Lex.Items.Schema.Presets

  resources do
    resource Item
    resource ItemType
  end

  def list(scope),
    do: Item |> Ash.Query.sort(inserted_at: :desc, id: :desc) |> Ash.read(scope: scope)

  def list_types(scope),
    do: ItemType |> Ash.Query.sort(inserted_at: :asc) |> Ash.read(scope: scope)

  def list_type_schemas(scope) do
    with {:ok, records} <- list_types(scope) do
      {:ok, Presets.all() ++ Enum.map(records, &ItemType.to_schema/1)}
    end
  end

  def find_type_schema(schemas, id), do: Enum.find(schemas, &(&1["id"] == id))

  def get_type(id, opts), do: Ash.get(ItemType, id, Keyword.put(opts, :not_found_error?, false))

  def schema({:preset, key}, _opts), do: {:ok, Presets.fetch(key)}

  def schema({:custom, id}, opts) do
    with {:ok, %ItemType{} = type} <- get_type(id, opts), do: {:ok, ItemType.to_schema(type)}
  end

  def schema(key, opts) do
    case schema({:preset, key}, opts) do
      {:ok, nil} -> schema({:custom, key}, opts)
      result -> result
    end
  end

  def paste_rules(scope, type_key, field) do
    with {:ok, true} <-
           Access.check_privilege(scope.user, scope.space.id, :author_shared_content),
         {:ok, %{} = type} <- schema(type_key, scope: scope) do
      Enum.filter(type["automations"], &(&1["on_paste"] == field))
    else
      _other -> []
    end
  end

  def subscribe(space_id), do: Phoenix.PubSub.subscribe(Lex.PubSub, "items:#{space_id}")
end
