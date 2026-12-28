defmodule Lex.Access do
  use Ash.Domain, otp_app: :lex, extensions: [AshPaperTrail.Domain]

  resources do
    resource Lex.Access.Source
    resource Lex.Access.SpaceSource
    resource Lex.Access.WhitelistedEmail
    resource Lex.Access.Grant
    resource Lex.Access.Verification
    resource Lex.Access.Grant.Version
  end

  alias Lex.Access.Grant
  alias Lex.Accounts.Membership
  alias Lex.Accounts.Space
  require Ash.Expr
  require Ash.Query

  def cutoff(now \\ DateTime.utc_now()),
    do: DateTime.add(now, -Application.get_env(:lex, :verification_ttl, 3600), :second)

  def eligible?(user_id, space_id) do
    user_id
    |> eligible_spaces()
    |> Ash.Query.filter(id == ^space_id)
    |> Ash.exists?(authorize?: false)
  end

  def eligible_space_ids(nil), do: []

  def eligible_space_ids(user_id) do
    user_id
    |> eligible_spaces()
    |> Ash.Query.select([:id])
    |> Ash.read!(authorize?: false)
    |> Enum.map(& &1.id)
  end

  @doc "Build the eligibility query for use inside trusted access checks."
  def eligible_spaces(user_id) do
    current = current_source_grant()
    available = available_link()

    Space
    |> Ash.Query.filter(
      owner_id == ^user_id or
        exists(direct_grants, user_id == ^user_id and is_nil(revoked_at)) or
        exists(
          source_links,
          ^available and
            exists(
              source.grants,
              user_id == ^user_id and ^current
            )
        )
    )
  end

  def available_link do
    Ash.Expr.expr(is_nil(disabled_at) and source.available and is_nil(source.disabled_at))
  end

  def current_source_grant do
    cutoff = cutoff()
    Ash.Expr.expr(is_nil(revoked_at) and last_verified_at > ^cutoff)
  end

  def status(user_id, space_id) do
    cond do
      eligible?(user_id, space_id) ->
        :eligible

      Grant
      |> Ash.Query.filter(
        user_id == ^user_id and is_nil(revoked_at) and is_nil(source.disabled_at) and
            exists(source.connections, space_id == ^space_id and is_nil(disabled_at))
      )
      |> Ash.exists?(authorize?: false) ->
        :unverified

      true ->
        :lost
    end
  end

  def origins(scope, memberships) do
    if Membership.Permissions.check_owner(scope.user.id, scope.space.id) == {:ok, true} do
      current = current_source_grant()
      available = available_link()
      members = Map.new(memberships, &{&1.user_id, Membership.label(&1)})

      titles =
        Lex.Access.SpaceSource
        |> Ash.Query.filter(space_id == ^scope.space.id and ^available)
        |> Ash.Query.load(:source)
        |> Ash.read!(authorize?: false)
        |> Map.new(&{&1.source_id, &1.source.title})

      ids = Map.keys(titles)

      Grant
      |> Ash.Query.filter(
        (space_id == ^scope.space.id and is_nil(revoked_at)) or
          (source_id in ^ids and ^current)
      )
      |> Ash.read!(authorize?: false)
      |> Enum.group_by(& &1.user_id, fn grant ->
        case grant.source_id do
          nil -> {:direct, Map.get(members, grant.granted_by_user_id)}
          id -> {:telegram, Map.fetch!(titles, id)}
        end
      end)
    else
      %{}
    end
  end
end
