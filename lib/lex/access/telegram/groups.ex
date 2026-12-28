defmodule Lex.Access.Telegram.Groups do
  @moduledoc "The group creator and destination space owner must be the same person."
  alias Lex.Access.Grant
  alias Lex.Access.Reconciliation
  alias Lex.Access.Source
  alias Lex.Access.SourceGrants
  alias Lex.Access.SpaceSource
  alias Lex.Access.Telegram.Sync
  alias Lex.Accounts.Membership
  require Ash.Query

  def discover(scope, connected_ids) do
    with true <- owner?(scope),
         %{} = identity <- Sync.identity(scope.user.id) do
      Source
      |> Ash.Query.filter(
        provider == :telegram and available and is_nil(disabled_at) and id not in ^connected_ids and
          (is_nil(claimed_by_user_id) or claimed_by_user_id == ^scope.user.id)
      )
      |> Ash.Query.sort(title: :asc)
      |> Ash.read!(authorize?: false)
      |> Enum.reduce(%{groups: [], incomplete?: false}, fn source, result ->
        case check(source, identity) do
          :creator -> %{result | groups: [Map.take(source, [:id, :title]) | result.groups]}
          :unknown -> %{result | incomplete?: true}
          {:retry, _} -> %{result | incomplete?: true}
          _ -> result
        end
      end)
      |> Map.update!(:groups, &Enum.reverse/1)
    else
      _ -> %{groups: [], incomplete?: false}
    end
  end

  defp owner?(scope),
    do: Membership.Permissions.check_owner(scope.user.id, scope.space.id) == {:ok, true}

  defp check(source, identity) do
    provider = Application.get_env(:lex, :telegram_provider, Lex.Access.Telegram.Provider)
    provider.check(source.subject, identity.subject)
  end

  def connections(scope) do
    if owner?(scope) do
      SpaceSource
      |> Ash.Query.filter(
        space_id == ^scope.space.id and is_nil(disabled_at) and is_nil(source.disabled_at)
      )
      |> Ash.Query.load(:source)
      |> Ash.read!(authorize?: false)
    else
      []
    end
  end

  def connect(scope, id) do
    with true <- owner?(scope),
         {:ok, id} <- Ecto.UUID.cast(id),
         %{} = identity <- Sync.identity(scope.user.id),
         {:ok, %Source{} = source} <- Ash.get(Source, id, authorize?: false),
         :creator <- check(source, identity) do
      result =
        Reconciliation.apply_changes(fn ->
          current = lock(id)

          unless current.available and is_nil(current.disabled_at) and
                   current.claimed_by_user_id in [nil, scope.user.id] and owner?(scope),
                 do: Lex.Repo.rollback(:forbidden)

          if is_nil(current.claimed_at),
            do:
              Ash.update!(
                current,
                %{claimed_at: DateTime.utc_now(), claimed_by_user_id: scope.user.id},
                authorize?: false
              )

          Ash.create!(
            SpaceSource,
            %{
              source_id: id,
              space_id: scope.space.id,
              connected_by_user_id: scope.user.id,
              disabled_at: nil
            },
            authorize?: false,
            upsert?: true,
            upsert_identity: :unique_space_source,
            upsert_fields: [:disabled_at, :connected_by_user_id]
          )

          SourceGrants.affected_memberships(id)
        end)

      if result == :ok, do: Sync.refresh_source(source)
      result
    else
      _ -> {:error, :forbidden}
    end
  end

  def disconnect(scope, id) do
    with true <- owner?(scope), {:ok, id} <- Ecto.UUID.cast(id) do
      Reconciliation.apply_changes(fn ->
        lock(id)

        link =
          SpaceSource
          |> Ash.Query.filter(
            source_id == ^id and space_id == ^scope.space.id and is_nil(disabled_at)
          )
          |> Ash.read_one!(authorize?: false)

        if !link, do: Lex.Repo.rollback(:missing)

        affected =
          SourceGrants.affected_memberships(id)
          |> Enum.filter(fn {_, space_id} -> space_id == scope.space.id end)

        Ash.update!(link, %{disabled_at: DateTime.utc_now()}, authorize?: false)
        affected
      end)
    else
      _ -> {:error, :forbidden}
    end
  end

  def disable(scope, id) do
    with true <- owner?(scope), {:ok, id} <- Ecto.UUID.cast(id) do
      Reconciliation.apply_changes(fn ->
        source = lock(id)
        unless source.claimed_by_user_id == scope.user.id, do: Lex.Repo.rollback(:forbidden)
        Ash.update!(source, %{disabled_at: DateTime.utc_now()}, authorize?: false)
        SourceGrants.affected_memberships(id)
      end)
    else
      _ -> {:error, :forbidden}
    end
  end

  defp lock(id) do
    Source
    |> Ash.Query.filter(id == ^id)
    |> Ash.Query.lock("FOR UPDATE")
    |> Ash.read_one!(authorize?: false) || Lex.Repo.rollback(:missing)
  end

  def provenance(scope) do
    if owner?(scope) do
      titles = Map.new(connections(scope), &{&1.source_id, &1.source.title})
      ids = Map.keys(titles)
      members = Membership.list!(scope) |> Map.new(&{&1.user_id, Membership.label(&1)})

      Grant
      |> Ash.Query.filter(
        is_nil(revoked_at) and (space_id == ^scope.space.id or source_id in ^ids)
      )
      |> Ash.read!(authorize?: false)
      |> Enum.group_by(& &1.user_id, fn grant ->
        case grant.source_id do
          nil ->
            "Access granted by " <> Map.get(members, grant.granted_by_user_id, "former member")

          id ->
            "Telegram · " <> Map.fetch!(titles, id)
        end
      end)
    else
      %{}
    end
  end
end
