defmodule Lex.Access.Telegram.Groups do
  @moduledoc "The group creator and destination space owner must be the same person."
  alias Lex.Access.Changes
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
        provider == :telegram and available and id not in ^connected_ids and
          (is_nil(claimed_by_user_id) or claimed_by_user_id == ^scope.user.id)
      )
      |> Ash.Query.sort(title: :asc)
      |> Ash.read!(authorize?: false)
      |> Enum.reduce(%{groups: [], incomplete?: false}, fn source, result ->
        case verify_creator(source, identity) do
          :ok ->
            group = Map.take(source, [:id, :title, :bot_role])
            %{result | groups: [group | result.groups]}

          {:error, :ownership_unverified} ->
            %{result | incomplete?: true}

          {:error, :forbidden} ->
            result
        end
      end)
      |> Map.update!(:groups, &Enum.reverse/1)
    else
      _ -> %{groups: [], incomplete?: false}
    end
  end

  defp owner?(scope),
    do: Membership.Permissions.check_owner(scope.user.id, scope.space.id) == {:ok, true}

  defp verify_creator(source, identity) do
    provider = Application.get_env(:lex, :telegram_provider, Lex.Access.Telegram.Provider)

    case provider.check(source.subject, identity.subject) do
      :creator -> :ok
      :unknown -> {:error, :ownership_unverified}
      {:retry, _} -> {:error, :ownership_unverified}
      _ -> {:error, :forbidden}
    end
  end

  def connections(scope) do
    if owner?(scope) do
      SpaceSource
      |> Ash.Query.filter(space_id == ^scope.space.id and is_nil(disabled_at))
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
         :ok <- verify_creator(source, identity) do
      result =
        Changes.apply_changes(fn ->
          current = lock(id)

          unless Source.available?(current) and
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
      {:error, :ownership_unverified} = error -> error
      _ -> {:error, :forbidden}
    end
  end

  def disconnect(scope, id) do
    with true <- owner?(scope), {:ok, id} <- Ecto.UUID.cast(id) do
      Changes.apply_changes(fn ->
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

  defp lock(id) do
    Source
    |> Ash.Query.filter(id == ^id)
    |> Ash.Query.lock("FOR UPDATE")
    |> Ash.read_one!(authorize?: false) || Lex.Repo.rollback(:missing)
  end
end
