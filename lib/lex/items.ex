defmodule Lex.Items do
  use Ash.Domain

  alias Lex.Accounts.Membership.Access
  alias Lex.Items.{Item, ItemType, Presets}

  resources do
    resource Item
    resource ItemType
  end

  def list(scope),
    do: Item |> Ash.Query.sort(inserted_at: :desc, id: :desc) |> Ash.read(scope: scope)

  def list_types(scope),
    do: ItemType |> Ash.Query.sort(inserted_at: :asc) |> Ash.read(scope: scope)

  def get_type(id, opts), do: Ash.get(ItemType, id, Keyword.put(opts, :not_found_error?, false))

  def definition({:preset, key}, _opts), do: {:ok, Presets.fetch(key)}

  def definition({:custom, id}, opts) do
    with {:ok, %ItemType{} = type} <- get_type(id, opts), do: {:ok, ItemType.to_definition(type)}
  end

  def definition(key, opts) do
    case definition({:preset, key}, opts) do
      {:ok, nil} -> definition({:custom, key}, opts)
      result -> result
    end
  end

  def paste_rules(scope, type_key, field) do
    with {:ok, true} <-
           Access.check_privilege(scope.user, scope.space.id, :author_shared_content),
         {:ok, %{} = type} <- definition(type_key, scope: scope) do
      Enum.filter(type["automations"], &(&1["on_paste"] == field))
    else
      _other -> []
    end
  end

  def subscribe(space_id), do: Phoenix.PubSub.subscribe(Lex.PubSub, "items:#{space_id}")
end
