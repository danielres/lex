defmodule Lex.Access.WhitelistedEmails do
  alias Lex.Access.{Grant, WhitelistedEmail, Reconciliation}
  alias Lex.Accounts.{ExternalIdentity, Membership}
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

  def add(scope, input) when is_binary(input) do
    email = input |> String.trim() |> String.downcase()

    if manager?(scope) and Regex.match?(~r/\A[^\s@]+@[^\s@]+\.[^\s@]+\z/, email) do
      Reconciliation.apply_changes(fn ->
        case Ash.create(
               WhitelistedEmail,
               %{email: email, space_id: scope.space.id, added_by_user_id: scope.user.id},
               authorize?: false
             ) do
          {:ok, entry} ->
            case ExternalIdentity
                 |> Ash.Query.filter(provider == :google and email_verified and email == ^email)
                 |> Ash.read!(authorize?: false) do
              [identity] -> match_entry(entry, identity)
              _ -> []
            end

          {:error, _} ->
            Lex.Repo.rollback(:invalid_email)
        end
      end)
    else
      {:error, :invalid_email}
    end
  end

  def match_verified(user) do
    case ExternalIdentity
         |> Ash.Query.filter(
           user_id == ^user.id and provider == :google and email_verified and not is_nil(email)
         )
         |> Ash.read_one!(authorize?: false) do
      nil ->
        :ok

      identity ->
        Reconciliation.apply_changes(fn ->
          WhitelistedEmail
          |> Ash.Query.filter(
            email == ^identity.email and is_nil(matched_at) and is_nil(removed_at)
          )
          |> Ash.Query.lock("FOR UPDATE")
          |> Ash.read!(authorize?: false)
          |> Enum.flat_map(&match_entry(&1, identity))
        end)
    end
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
      Reconciliation.apply_changes(fn ->
        entry =
          WhitelistedEmail
          |> Ash.Query.filter(id == ^id and space_id == ^scope.space.id and is_nil(removed_at))
          |> Ash.Query.lock("FOR UPDATE")
          |> Ash.read_one!(authorize?: false)

        if !entry, do: Lex.Repo.rollback(:missing)
        now = DateTime.utc_now()
        Ash.update!(entry, %{removed_at: now}, authorize?: false)

        Grant
        |> Ash.Query.filter(whitelisted_email_id == ^id and is_nil(revoked_at))
        |> Ash.read!(authorize?: false)
        |> Enum.map(fn grant ->
          Ash.update!(grant, %{revoked_at: now, revoked_by_user_id: scope.user.id},
            authorize?: false
          )

          {grant.user_id, grant.space_id}
        end)
      end)
    else
      _ -> {:error, :forbidden}
    end
  end

  defp manager?(scope),
    do:
      Membership.Permissions.check_privilege(scope.user, scope.space.id, :manage_members) ==
        {:ok, true}
end
