defmodule Lex.Access.Telegram.Sync do
  @moduledoc "Durable verification queue, one check per Telegram identity and group."
  alias Lex.Access.{Grant, Reconciliation, Source, SpaceSource, Verification}
  alias Lex.Accounts.ExternalIdentity
  require Ash.Query
  require Logger

  def identity(user_id) do
    ExternalIdentity
    |> Ash.Query.filter(user_id == ^user_id and provider == :telegram)
    |> Ash.read_one!(authorize?: false)
  end

  def refresh_user(user_id) do
    if identity = identity(user_id) do
      sources =
        Source
        |> Ash.Query.filter(available and is_nil(disabled_at) and not is_nil(claimed_at))
        |> Ash.read!(authorize?: false)

      Enum.each(sources, &schedule(&1, identity))
    end

    :ok
  end

  def refresh_source(source) do
    identities =
      ExternalIdentity |> Ash.Query.filter(provider == :telegram) |> Ash.read!(authorize?: false)

    Enum.each(identities, &schedule(source, &1))
  end

  def schedule(source, identity) do
    Ash.create!(
      Verification,
      %{
        source_id: source.id,
        external_identity_id: identity.id,
        next_check_at: DateTime.utc_now(),
        failures: 0
      },
      authorize?: false,
      upsert?: true,
      upsert_identity: :unique_verification,
      upsert_fields: [:next_check_at]
    )
  end

  def pairs(source_id) do
    users =
      Grant
      |> Ash.Query.filter(source_id == ^source_id and is_nil(revoked_at))
      |> Ash.read!(authorize?: false)

    spaces = connections(source_id)
    for grant <- users, link <- spaces, do: {grant.user_id, link.space_id}
  end

  def connections(source_id) do
    SpaceSource
    |> Ash.Query.filter(source_id == ^source_id and is_nil(disabled_at))
    |> Ash.read!(authorize?: false)
  end

  def verify(job) do
    provider = Application.get_env(:lex, :telegram_provider, Lex.Access.Telegram.Provider)
    result = provider.check(job.source.subject, job.external_identity.subject)

    Reconciliation.apply_changes(fn ->
      current =
        Verification
        |> Ash.Query.filter(id == ^job.id)
        |> Ash.Query.lock("FOR UPDATE")
        |> Ash.read_one!(authorize?: false)

      if current.updated_at != job.updated_at do
        []
      else
        persist(current, job.external_identity, result)
      end
    end)
  end

  def observe(source, identity, update_id, result) do
    unless Verification
           |> Ash.Query.filter(source_id == ^source.id and external_identity_id == ^identity.id)
           |> Ash.exists?(authorize?: false),
           do: schedule(source, identity)

    Reconciliation.apply_changes(fn ->
      job =
        Verification
        |> Ash.Query.filter(source_id == ^source.id and external_identity_id == ^identity.id)
        |> Ash.Query.lock("FOR UPDATE")
        |> Ash.read_one!(authorize?: false)

      cond do
        is_nil(job) ->
          schedule(source, identity)
          []

        job.last_update_id && job.last_update_id >= update_id ->
          []

        true ->
          job = Ash.update!(job, %{last_update_id: update_id}, authorize?: false)
          persist(job, identity, result)
      end
    end)
  end

  defp persist(job, identity, result) do
    now = DateTime.utc_now()

    source =
      Source
      |> Ash.Query.filter(id == ^job.source_id)
      |> Ash.Query.lock("FOR UPDATE")
      |> Ash.read_one!(authorize?: false)

    grant =
      Grant
      |> Ash.Query.filter(
        user_id == ^identity.user_id and source_id == ^source.id and is_nil(revoked_at)
      )
      |> Ash.read_one!(authorize?: false)

    {delay, failures} = interval(result, job.failures)

    Ash.update!(job, %{next_check_at: DateTime.add(now, delay, :second), failures: failures},
      authorize?: false
    )

    cond do
      not source.available or not is_nil(source.disabled_at) ->
        []

      result in [:creator, :member] ->
        if grant do
          Ash.update!(grant, %{last_verified_at: now}, action: :verify, authorize?: false)
        else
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
        end

        affected(source, identity)

      result == :absent && grant ->
        Ash.update!(grant, %{revoked_at: now}, authorize?: false)
        affected(source, identity)

      grant ->
        affected(source, identity)

      true ->
        []
    end
  end

  defp affected(source, identity),
    do: Enum.map(connections(source.id), &{identity.user_id, &1.space_id})

  def interval(result, _) when result in [:creator, :member, :absent],
    do: {Application.get_env(:lex, :verification_interval, 900), 0}

  def interval(result, failures) do
    delay = Enum.at([60, 300, 900], failures, 900)

    delay =
      case result do
        {:retry, seconds} -> max(delay, seconds)
        _ -> delay
      end

    {delay, failures + 1}
  end

  def run_due do
    now = DateTime.utc_now()

    jobs =
      Verification
      |> Ash.Query.filter(
        next_check_at <= ^now and source.available and is_nil(source.disabled_at)
      )
      |> Ash.Query.sort(:next_check_at)
      |> Ash.Query.limit(40)
      |> Ash.Query.load([:source, :external_identity])
      |> Ash.read!(authorize?: false)

    jobs
    |> Task.async_stream(&verify/1, max_concurrency: 4, timeout: 15_000, on_timeout: :kill_task)
    |> Enum.each(fn
      {:ok, :ok} -> :ok
      _ -> Logger.warning("Telegram verification failed")
    end)
  end

  def expire do
    cutoff = Lex.Access.cutoff()

    stale =
      Grant
      |> Ash.Query.filter(
        not is_nil(source_id) and is_nil(revoked_at) and last_verified_at <= ^cutoff
      )
      |> Ash.read!(authorize?: false)

    if stale != [] do
      Logger.warning("Stale Telegram verifications: #{length(stale)}")

      Reconciliation.apply_changes(fn ->
        for grant <- stale,
            link <- connections(grant.source_id),
            do: {grant.user_id, link.space_id}
      end)
    end
  end
end
