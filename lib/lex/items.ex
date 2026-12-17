defmodule Lex.Items do
  use Ash.Domain

  alias __MODULE__, as: This
  alias Lex.Accounts.Membership.Access

  resources do
    resource This.Item
    resource This.ItemType
  end

  def list(scope),
    do: This.Item |> Ash.Query.sort(inserted_at: :desc, id: :desc) |> Ash.read(scope: scope)

  def list_types(scope),
    do: This.ItemType |> Ash.Query.sort(inserted_at: :asc) |> Ash.read(scope: scope)

  def list_type_schemas(scope) do
    with {:ok, records} <- list_types(scope) do
      {:ok, This.Schema.Presets.all() ++ Enum.map(records, &This.ItemType.to_schema/1)}
    end
  end

  def find_type_schema(schemas, id), do: Enum.find(schemas, &(&1["id"] == id))

  def get_type(id, opts),
    do: Ash.get(This.ItemType, id, Keyword.put(opts, :not_found_error?, false))

  def schema({:preset, key}, _opts), do: {:ok, This.Schema.Presets.fetch(key)}

  def schema({:custom, id}, opts) do
    with {:ok, %This.ItemType{} = type} <- get_type(id, opts),
         do: {:ok, This.ItemType.to_schema(type)}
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
