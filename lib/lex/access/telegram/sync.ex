defmodule Lex.Access.Telegram.Sync do
  @moduledoc "Durable verification queue, one check per Telegram identity and group."
  alias Lex.Access.Changes
  alias Lex.Access.Source
  alias Lex.Access.SourceGrants
  alias Lex.Access.Verification
  alias Lex.Accounts.ExternalIdentity
  alias Lex.ProviderConfig
  require Ash.Expr
  require Ash.Query
  require Logger

  @batch_size 40

  def identity(user_id) do
    ExternalIdentity
    |> Ash.Query.filter(user_id == ^user_id and provider == :telegram)
    |> Ash.read_one!(authorize?: false)
  end

  defp active_source do
    Ash.Expr.expr(
      available and not is_nil(claimed_at) and
        exists(connections, is_nil(disabled_at))
    )
  end

  def refresh_after_login(user_id) do
    if ProviderConfig.telegram_auth_enabled?(), do: refresh_user(user_id)
  end

  def refresh_user(user_id) do
    if identity = identity(user_id) do
      sources =
        Source
        |> Ash.Query.filter(^active_source())
        |> Ash.read!(authorize?: false)

      Enum.each(sources, &schedule(&1, identity))
    end

    :ok
  end

  def refresh_source(source) do
    active? =
      Source
      |> Ash.Query.filter(id == ^source.id and ^active_source())
      |> Ash.exists?(authorize?: false)

    if active? do
      ExternalIdentity
      |> Ash.Query.filter(provider == :telegram)
      |> Ash.read!(authorize?: false)
      |> Enum.each(&schedule(source, &1))
    end

    :ok
  end

  defp schedule(source, identity) do
    Verification.schedule!(source.id, identity.id, authorize?: false)
  end

  defp verify(job) do
    provider = Application.get_env(:lex, :telegram_provider, Lex.Access.Telegram.Provider)
    result = provider.check(job.source.subject, job.external_identity.subject)

    Changes.apply_changes(fn ->
      current =
        Verification
        |> Ash.Query.filter(id == ^job.id)
        |> Ash.Query.lock("FOR UPDATE")
        |> Ash.read_one!(authorize?: false)

      if current.updated_at != job.updated_at do
        []
      else
        persist(current, job.source, job.external_identity, result)
      end
    end)
  end

  # Telegram can restart update numbering after a week without events.
  # The ID orders events within the same second.
  def newer_update?(%{last_update_date: nil}, _update), do: true
  def newer_update?(record, {date, id}), do: {date, id} > last_update(record)

  defp last_update(record), do: {record.last_update_date, record.last_update_id}

  def observe(source, identity, {date, id}, result) do
    Changes.apply_changes(fn ->
      query =
        Ash.Query.filter(
          Verification,
          source_id == ^source.id and external_identity_id == ^identity.id
        )

      job = query |> Ash.Query.lock("FOR UPDATE") |> Ash.read_one!(authorize?: false)
      job = job || schedule(source, identity)

      if newer_update?(job, {date, id}) do
        attrs = %{last_update_date: date, last_update_id: id}
        job = Ash.update!(job, attrs, authorize?: false)
        persist(job, source, identity, result)
      else
        []
      end
    end)
  end

  defp persist(job, source, identity, result) do
    current = Ash.get!(Source, source.id, lock: "FOR UPDATE", authorize?: false)

    # A check started before the bot left must not restore access after it returns.
    if last_update(current) == last_update(source) and Source.available?(current) do
      now = DateTime.utc_now()
      schedule_next_check(job, result, now)
      SourceGrants.observe(current, identity, result, now)
    else
      []
    end
  end

  defp schedule_next_check(job, result, now) do
    {delay, failures} = interval(result, job.failures)
    next_check_at = if delay, do: DateTime.add(now, delay, :second)

    Ash.update!(job, %{next_check_at: next_check_at, failures: failures}, authorize?: false)
  end

  # Retain the webhook cursor while waiting for the next discovery or join.
  def interval(:absent, _), do: {nil, 0}

  def interval(result, _) when result in [:creator, :member],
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

    # TODO: Investigate prioritizing renewals if large discovery batches
    # delay active grants past their expiry. See scaling.md.
    jobs =
      Verification
      |> Ash.Query.filter(next_check_at <= ^now and exists(source, ^active_source()))
      |> Ash.Query.sort(:next_check_at)
      |> Ash.Query.limit(@batch_size)
      |> Ash.Query.load([:source, :external_identity])
      |> Ash.read!(authorize?: false)

    completed =
      Lex.Access.Telegram.TaskSupervisor
      |> Task.Supervisor.async_stream_nolink(jobs, &verify/1,
        max_concurrency: 4,
        timeout: 15_000,
        on_timeout: :kill_task
      )
      |> Enum.count(&(&1 == {:ok, :ok}))

    if completed < length(jobs), do: Logger.warning("Telegram verification failed")
    if completed == @batch_size, do: :more, else: :ok
  end
end
