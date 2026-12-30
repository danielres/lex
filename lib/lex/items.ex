defmodule Lex.Items do
  use Ash.Domain

  require Ash.Query

  alias Lex.Accounts.Membership.Permissions
  alias Lex.Items.Automations
  alias Lex.Items.Item
  alias Lex.Items.Schema
  alias Lex.Items.Type
  alias Lex.Items.TypeVisibility

  resources do
    resource Item
    resource Type
    resource TypeVisibility
  end

  def create(type_key, attrs, scope) do
    reference = if Schema.Presets.fetch(type_key), do: "preset_key", else: "item_type_id"
    Ash.create(Item, Map.put(attrs, reference, type_key), scope: scope)
  end

  def list(scope), do: list_by_type(scope, nil)

  def list_by_type(scope, type_key) do
    Item
    |> filter_type(type_key)
    |> Ash.Query.sort(inserted_at: :desc, id: :desc)
    |> Ash.read(scope: scope)
  end

  defp filter_type(query, nil), do: query

  defp filter_type(query, key) do
    if Schema.Presets.fetch(key),
      do: Ash.Query.filter(query, preset_key == ^key),
      else: Ash.Query.filter(query, item_type_id == ^key)
  end

  def type_keys_by_item_id(scope) do
    query = Ash.Query.select(Item, [:id, :preset_key, :item_type_id])

    with {:ok, items} <- Ash.read(query, scope: scope) do
      {:ok, Map.new(items, &{&1.id, Item.type_key(&1)})}
    end
  end

  def list_types(scope),
    do: Type |> Ash.Query.sort(inserted_at: :asc) |> Ash.read(scope: scope)

  def list_type_schemas(scope) do
    with {:ok, records} <- list_types(scope) do
      {:ok, Schema.Presets.all() ++ Enum.map(records, &Type.to_schema/1)}
    end
  end

  def find_type_schema(schemas, id), do: Enum.find(schemas, &(&1["id"] == id))

  def get_type(id, opts),
    do: Ash.get(Type, id, Keyword.put(opts, :not_found_error?, false))

  def schema({:preset, key}, _opts), do: {:ok, Schema.Presets.fetch(key)}

  def schema({:custom, id}, opts) do
    with {:ok, %Type{} = type} <- get_type(id, opts),
         do: {:ok, Type.to_schema(type)}
  end

  def schema(key, opts) do
    case schema({:preset, key}, opts) do
      {:ok, nil} -> schema({:custom, key}, opts)
      result -> result
    end
  end

  def change_rules(scope, type_key, field, url) do
    with {:ok, true} <-
           Permissions.check_privilege(scope.user, scope.space.id, :author_shared_content),
         {:ok, %{} = type} <- schema(type_key, scope: scope) do
      Enum.filter(type["automations"], fn rule ->
        rule["on_change"] == field and Automations.supports?(rule["action"], url)
      end)
    else
      _other -> []
    end
  end

  def subscribe(space_id), do: Phoenix.PubSub.subscribe(Lex.PubSub, "items:#{space_id}")
end
