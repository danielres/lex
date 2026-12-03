defmodule Lex.Changes.RelateActorMembership do
  use Ash.Resource.Change

  alias Lex.Accounts.Membership

  @impl true
  def change(changeset, _options, %{actor: nil}), do: changeset

  def change(changeset, options, %{actor: actor, tenant: tenant}) do
    attribute = Keyword.fetch!(options, :attribute)

    Ash.Changeset.before_action(changeset, fn changeset ->
      case Membership
           |> Ash.Query.for_read(:own, %{}, actor: actor, tenant: tenant)
           |> Ash.read_one(actor: actor, tenant: tenant) do
        {:ok, %Membership{id: id}} ->
          changeset |> Ash.Changeset.force_change_attribute(attribute, id)

        {:ok, nil} ->
          changeset

        {:error, error} ->
          changeset |> Ash.Changeset.add_error(error)
      end
    end)
  end
end
