defmodule Lex.Access.SourceGrants do
  @moduledoc "Apply verification results and identify affected memberships across linked spaces."
  alias Lex.Access.Grant
  alias Lex.Access.Reconciliation
  alias Lex.Access.Source
  alias Lex.Access.SpaceSource
  require Ash.Query
  require Logger

  def invalidate(source_id) do
    source_id
    |> grants()
    |> Enum.each(&clear_verification/1)
  end

  defp clear_verification(grant) do
    Ash.update!(grant, %{last_verified_at: nil}, action: :verify, authorize?: false)
  end

  defp grants(source_id) do
    Grant
    |> Ash.Query.filter(source_id == ^source_id and is_nil(revoked_at))
    |> Ash.read!(authorize?: false)
  end

  def affected_memberships(source_id) do
    affected_memberships(source_id, grants(source_id))
  end

  defp affected_memberships(source_id, grants) do
    spaces = connections(source_id)
    for grant <- grants, link <- spaces, do: {grant.user_id, link.space_id}
  end

  defp connections(source_id) do
    SpaceSource
    |> Ash.Query.filter(source_id == ^source_id and is_nil(disabled_at))
    |> Ash.read!(authorize?: false)
  end

  def observe(source_id, identity, result, now) do
    source =
      Source
      |> Ash.Query.filter(id == ^source_id)
      |> Ash.Query.lock("FOR UPDATE")
      |> Ash.read_one!(authorize?: false)

    grant =
      Grant
      |> Ash.Query.filter(
        user_id == ^identity.user_id and source_id == ^source.id and is_nil(revoked_at)
      )
      |> Ash.Query.lock("FOR UPDATE")
      |> Ash.read_one!(authorize?: false)

    cond do
      not source.available or not is_nil(source.disabled_at) ->
        []

      result in [:creator, :member] and not is_nil(grant) ->
        Ash.update!(grant, %{last_verified_at: now}, action: :verify, authorize?: false)
        if current?(grant, now), do: [], else: affected(source, identity)

      result in [:creator, :member] ->
        Ash.create!(
          Grant,
          %{
            user_id: identity.user_id,
            external_identity_id: identity.id,
            source_id: source.id,
            granted_at: now,
            last_verified_at: now,
            granted_by_user_id: source.claimed_by_user_id
          },
          authorize?: false
        )

        affected(source, identity)

      result == :absent && grant ->
        Ash.update!(grant, %{revoked_at: now}, authorize?: false)
        affected(source, identity)

      true ->
        []
    end
  end

  defp current?(%{last_verified_at: nil}, _now), do: false

  defp current?(grant, now) do
    DateTime.after?(grant.last_verified_at, Lex.Access.cutoff(now))
  end

  defp affected(source, identity),
    do: Enum.map(connections(source.id), &{identity.user_id, &1.space_id})

  def expire do
    # TODO: Consider bounded batches if outages cause long lock waits. See scaling.md.
    cutoff = Lex.Access.cutoff()

    Reconciliation.apply_changes(fn ->
      stale =
        Grant
        |> Ash.Query.filter(
          not is_nil(source_id) and is_nil(revoked_at) and last_verified_at <= ^cutoff
        )
        |> Ash.Query.lock("FOR UPDATE")
        |> Ash.read!(authorize?: false)

      if stale != [], do: Logger.warning("Stale Telegram verifications: #{length(stale)}")

      stale
      |> Enum.group_by(& &1.source_id)
      |> Enum.flat_map(fn {source_id, grants} ->
        Enum.each(grants, &clear_verification/1)
        affected_memberships(source_id, grants)
      end)
    end)
  end
end
