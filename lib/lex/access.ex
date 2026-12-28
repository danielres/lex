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
  alias Lex.Accounts.Space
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
    cutoff = cutoff()

    Space
    |> Ash.Query.filter(
      owner_id == ^user_id or
        exists(direct_grants, user_id == ^user_id and is_nil(revoked_at)) or
        exists(
          source_links,
          is_nil(disabled_at) and source.available and is_nil(source.disabled_at) and
            exists(
              source.grants,
              user_id == ^user_id and is_nil(revoked_at) and last_verified_at > ^cutoff
            )
        )
    )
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
end
