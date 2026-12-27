defmodule Lex.Access.Invitations do
  alias Lex.Access.{Grant, Invitation, Reconciliation}
  alias Lex.Accounts.{ExternalIdentity, Membership}
  require Ash.Query

  def list(scope) do
    if manager?(scope) do
      Invitation
      |> Ash.Query.filter(space_id == ^scope.space.id and is_nil(revoked_at))
      |> Ash.Query.sort(inserted_at: :desc)
      |> Ash.read!(authorize?: false)
    else
      []
    end
  end

  def invite(scope, input) when is_binary(input) do
    email = input |> String.trim() |> String.downcase()

    if manager?(scope) and Regex.match?(~r/\A[^\s@]+@[^\s@]+\.[^\s@]+\z/, email) do
      Reconciliation.transaction(fn ->
        case Ash.create(
               Invitation,
               %{email: email, space_id: scope.space.id, invited_by_user_id: scope.user.id},
               authorize?: false
             ) do
          {:ok, invitation} ->
            case ExternalIdentity
                 |> Ash.Query.filter(provider == :google and email_verified and email == ^email)
                 |> Ash.read!(authorize?: false) do
              [identity] -> accept(invitation, identity)
              _ -> []
            end

          {:error, _} ->
            Lex.Repo.rollback(:invalid_invitation)
        end
      end)
    else
      {:error, :invalid_invitation}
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
        Reconciliation.transaction(fn ->
          Invitation
          |> Ash.Query.filter(
            email == ^identity.email and is_nil(accepted_at) and is_nil(revoked_at)
          )
          |> Ash.Query.lock("FOR UPDATE")
          |> Ash.read!(authorize?: false)
          |> Enum.flat_map(&accept(&1, identity))
        end)
    end
  end

  defp accept(invitation, identity) do
    now = DateTime.utc_now()

    Ash.update!(invitation, %{accepted_by_user_id: identity.user_id, accepted_at: now},
      authorize?: false
    )

    Ash.create!(
      Grant,
      %{
        space_id: invitation.space_id,
        invitation_id: invitation.id,
        user_id: identity.user_id,
        external_identity_id: identity.id,
        granted_at: now,
        granted_by_user_id: invitation.invited_by_user_id
      },
      authorize?: false
    )

    [{identity.user_id, invitation.space_id}]
  end

  def revoke(scope, id) do
    with true <- manager?(scope), {:ok, id} <- Ecto.UUID.cast(id) do
      Reconciliation.transaction(fn ->
        invitation =
          Invitation
          |> Ash.Query.filter(id == ^id and space_id == ^scope.space.id and is_nil(revoked_at))
          |> Ash.Query.lock("FOR UPDATE")
          |> Ash.read_one!(authorize?: false)

        if !invitation, do: Lex.Repo.rollback(:missing)
        now = DateTime.utc_now()
        Ash.update!(invitation, %{revoked_at: now}, authorize?: false)

        Grant
        |> Ash.Query.filter(invitation_id == ^id and is_nil(revoked_at))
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
      Membership.Access.check_privilege(scope.user, scope.space.id, :manage_members) ==
        {:ok, true}
end
