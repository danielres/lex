defmodule Lex.Accounts.FormerMember do
  @moduledoc """
  A read-only view of previously active, inactive memberships for former-member
  profiles and attribution. Intended to be read by active members without exposing 
  former members' identifiable info like name or slug.

  Shares the memberships table with `Lex.Accounts.Membership`, which owns
  writes and schema changes.
  """

  alias Lex.Accounts.Membership
  alias Lex.Scope

  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Accounts,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table("memberships")
    repo(Lex.Repo)
    migrate?(false)
  end

  resource do
    base_filter(expr(status != :active and not is_nil(slug)))
  end

  actions do
    defaults([:read])

    read :by_number do
      argument :number, :integer do
        allow_nil? false
        constraints min: 1
      end
    end
  end

  policies do
    policy action_type(:read) do
      authorize_if(Lex.Accounts.Membership.Checks.ActiveMember)
    end
  end

  field_policies do
    field_policy :slug do
      forbid_if always()
    end

    field_policy :* do
      authorize_if always()
    end
  end

  multitenancy do
    strategy(:attribute)
    attribute(:space_id)
  end

  attributes do
    uuid_v7_primary_key(:id)
    attribute(:space_id, :uuid, allow_nil?: false)
    attribute(:user_id, :uuid, allow_nil?: false)
    attribute(:status, :atom, allow_nil?: false)
    attribute(:slug, :string, public?: true)
    attribute(:inserted_at, :utc_datetime_usec, allow_nil?: false)
  end

  def find_by_number(scope, value) do
    query = Ash.Query.for_read(__MODULE__, :by_number, %{number: value}, scope: scope)

    with {:ok, members} <- query |> ordered() |> Ash.read(scope: scope) do
      number = Ash.Query.get_argument(query, :number)

      case Enum.at(members, number - 1) do
        nil -> {:ok, nil}
        member -> {:ok, %{id: member.id, former_number: number}}
      end
    end
  end

  def numbers_by_membership_id(_scope, []), do: %{}

  def numbers_by_membership_id(scope, ids) do
    __MODULE__
    |> ordered()
    |> Ash.read!(scope: scope)
    |> Enum.with_index(1)
    |> Map.new(fn {member, number} -> {member.id, %{former_number: number}} end)
    |> Map.take(ids)
  end

  defp ordered(query) do
    query
    |> Ash.Query.select([:id])
    |> Ash.Query.sort(inserted_at: :asc, id: :asc)
  end

  def get_membership(_scope, nil), do: nil

  def get_membership(scope, %{id: id}) do
    with true <- Scope.space_owner?(scope),
         {:ok, %Membership{status: status, slug: slug} = membership}
         when status != :active and is_binary(slug) <- scope |> Membership.get(id) do
      membership |> Ash.load!(:hue, scope: scope)
    else
      _ -> nil
    end
  end
end
