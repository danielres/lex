defmodule Lex.Access do
  use Ash.Domain, otp_app: :lex, extensions: [AshPaperTrail.Domain]

  resources do
    resource Lex.Access.Source
    resource Lex.Access.SpaceSource
    resource Lex.Access.Invitation
    resource Lex.Access.Grant
    resource Lex.Access.Verification
    resource Lex.Access.Grant.Version
  end

  alias Lex.Access.{Grant, SpaceSource}
  alias Lex.Accounts.Space
  require Ash.Query

  def cutoff(now \\ DateTime.utc_now()),
    do: DateTime.add(now, -Application.get_env(:lex, :verification_ttl, 3600), :second)

  def eligible?(user_id, space_id), do: space_id in eligible_space_ids(user_id)
  def eligible_space_ids(nil), do: []

  def eligible_space_ids(user_id) do
    owned =
      Space
      |> Ash.Query.filter(owner_id == ^user_id)
      |> Ash.Query.select([:id])
      |> Ash.read!(authorize?: false)

    grants =
      Grant
      |> Ash.Query.filter(user_id == ^user_id and is_nil(revoked_at))
      |> Ash.read!(authorize?: false)

    direct = for %{space_id: id} <- grants, id != nil, do: id
    cutoff = cutoff()

    source_ids =
      for %{source_id: id, last_verified_at: at} <- grants,
          id != nil and at != nil,
          DateTime.after?(at, cutoff),
          do: id

    connected =
      SpaceSource
      |> Ash.Query.filter(
        source_id in ^source_ids and is_nil(disabled_at) and is_nil(source.disabled_at) and
          source.available
      )
      |> Ash.read!(authorize?: false)

    Enum.uniq(Enum.map(owned, & &1.id) ++ direct ++ Enum.map(connected, & &1.space_id))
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
