defmodule Lex.Access.WhitelistedEmails do
  alias Lex.Access.Grant
  alias Lex.Access.Changes
  alias Lex.Access.WhitelistedEmail
  alias Lex.Accounts.ExternalIdentity
  alias Lex.Accounts.Membership
  require Ash.Query

  def list(scope) do
    if manager?(scope) do
      WhitelistedEmail
      |> Ash.Query.filter(space_id == ^scope.space.id and is_nil(removed_at))
      |> Ash.Query.sort(inserted_at: :desc)
      |> Ash.read!(authorize?: false)
    else
      []
    end
  end

  def invitations(scope) do
    entries = list(scope)
    ids = entries |> Enum.map(& &1.matched_user_id) |> Enum.reject(&is_nil/1)
    joined = joined_users(scope, ids)

    for entry <- entries do
      %{id: entry.id, email: entry.email, joined?: MapSet.member?(joined, entry.matched_user_id)}
    end
  end

  defp joined_users(_scope, []), do: MapSet.new()

  defp joined_users(scope, ids) do
    Membership
    |> Ash.Query.filter(user_id in ^ids)
    |> Ash.Query.select([:user_id])
    |> Ash.read!(scope: scope)
    |> MapSet.new(& &1.user_id)
  end

  def add(scope, input) when is_binary(input) do
    email = input |> String.trim() |> String.downcase()

    with true <- manager?(scope),
         true <- Regex.match?(~r/\A[^\s@]+@[^\s@]+\.[^\s@]+\z/, email),
         {:ok, _entry} <- create_entry(scope, email) do
      :ok
    else
      _ -> {:error, :invalid_email}
    end
  end

  defp create_entry(scope, email) do
    attrs = %{email: email, space_id: scope.space.id, added_by_user_id: scope.user.id}
    Ash.create(WhitelistedEmail, attrs, authorize?: false)
  end

  def sync_google(user) do
    Changes.apply_changes(fn ->
      identity =
        ExternalIdentity
        |> Ash.Query.filter(user_id == ^user.id and provider == :google)
        |> Ash.Query.lock("FOR UPDATE")
        |> Ash.read_one!(authorize?: false)

      email = if identity.email_verified, do: identity.email

      entries_for(user.id, email)
      |> Ash.Query.filter(is_nil(removed_at))
      |> Ash.Query.sort(:id)
      |> Ash.Query.lock("FOR UPDATE")
      |> Ash.read!(authorize?: false)
      |> Enum.flat_map(fn entry ->
        cond do
          is_nil(entry.matched_at) -> match_entry(entry, identity)
          email && Ash.CiString.compare(entry.email, email) == :eq -> []
          true -> revoke(entry.id, nil)
        end
      end)
    end)
  end

  defp entries_for(user_id, nil),
    do: Ash.Query.filter(WhitelistedEmail, matched_user_id == ^user_id)

  defp entries_for(user_id, email) do
    Ash.Query.filter(
      WhitelistedEmail,
      matched_user_id == ^user_id or (is_nil(matched_at) and email == ^email)
    )
  end

  defp match_entry(entry, identity) do
    now = DateTime.utc_now()

    Ash.update!(entry, %{matched_user_id: identity.user_id, matched_at: now}, authorize?: false)

    Ash.create!(
      Grant,
      %{
        space_id: entry.space_id,
        whitelisted_email_id: entry.id,
        user_id: identity.user_id,
        external_identity_id: identity.id,
        granted_at: now,
        granted_by_user_id: entry.added_by_user_id
      },
      authorize?: false
    )

    [{identity.user_id, entry.space_id}]
  end

  def remove(scope, id) do
    with true <- manager?(scope), {:ok, id} <- Ecto.UUID.cast(id) do
      Changes.apply_changes(fn ->
        entry =
          WhitelistedEmail
          |> Ash.Query.filter(id == ^id and space_id == ^scope.space.id and is_nil(removed_at))
          |> Ash.Query.lock("FOR UPDATE")
          |> Ash.read_one!(authorize?: false)

        if !entry, do: Lex.Repo.rollback(:missing)
        now = DateTime.utc_now()
        Ash.update!(entry, %{removed_at: now}, authorize?: false)

        revoke(id, scope.user.id)
      end)
    else
      _ -> {:error, :forbidden}
    end
  end

  defp revoke(id, actor_id) do
    Grant
    |> Ash.Query.filter(whitelisted_email_id == ^id and is_nil(revoked_at))
    |> Ash.read!(authorize?: false)
    |> Enum.map(fn grant ->
      Ash.update!(grant, %{revoked_at: DateTime.utc_now(), revoked_by_user_id: actor_id},
        authorize?: false
      )

      {grant.user_id, grant.space_id}
    end)
  end

  defp manager?(scope),
    do:
      Membership.Permissions.check_privilege(scope.user, scope.space.id, :manage_members) ==
        {:ok, true}
end
