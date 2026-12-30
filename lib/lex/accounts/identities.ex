defmodule Lex.Accounts.Identities do
  alias Lex.Access
  alias Lex.Accounts.{User, ExternalIdentity}
  alias Lex.Repo
  require Ash.Query

  def resolve(provider, %{"sub" => subject} = claims, actor, timestamp)
      when is_integer(subject) or (is_binary(subject) and subject != "") do
    result =
      Repo.transaction(fn ->
        identity = save_identity(provider, subject, claims, actor, timestamp)
        user = Ash.get!(User, identity.user_id, authorize?: false)
        {user, sync_grants(identity)}
      end)

    with {:ok, {user, changes}} <- result do
      Access.Changes.publish(changes)
      {:ok, user}
    end
  end

  def resolve(_, _, _, _), do: {:error, :missing_subject}

  defp sync_grants(%ExternalIdentity{provider: :google} = identity),
    do: Access.WhitelistedEmails.sync_google(identity)

  defp sync_grants(%ExternalIdentity{provider: :telegram}), do: []

  defp save_identity(provider, subject, claims, actor, timestamp) do
    subject = to_string(subject)
    identity = lock_identity(provider, subject)
    attrs = identity_attributes(claims, timestamp)

    result =
      if identity do
        ensure_owner(identity, actor)
        prevent_replay(identity, timestamp)
        Ash.update(identity, attrs, authorize?: false)
      else
        create_identity(provider, subject, actor, attrs)
      end

    case result do
      {:ok, record} -> record
      {:error, _} -> Repo.rollback(:identity_conflict)
    end
  end

  defp lock_identity(provider, subject) do
    ExternalIdentity
    |> Ash.Query.filter(provider == ^provider and subject == ^subject)
    |> Ash.Query.lock("FOR UPDATE")
    |> Ash.read_one!(authorize?: false)
  end

  defp ensure_owner(identity, actor) do
    if actor && identity.user_id != actor.id, do: Repo.rollback(:already_linked)
  end

  defp prevent_replay(identity, timestamp) do
    if timestamp && identity.last_telegram_timestamp >= timestamp, do: Repo.rollback(:replay)
  end

  defp create_identity(provider, subject, actor, attrs) do
    user = actor || Ash.create!(User, %{}, action: :register, authorize?: false)
    attrs = Map.merge(attrs, %{user_id: user.id, provider: provider, subject: subject})
    Ash.create(ExternalIdentity, attrs, authorize?: false)
  end

  defp identity_attributes(claims, timestamp) do
    %{
      name: claims["name"] || claims["given_name"],
      avatar_url: claims["picture"],
      email: claims["email"],
      email_verified: claims["email_verified"] in [true, "true"],
      last_authenticated_at: DateTime.utc_now(),
      last_telegram_timestamp: timestamp
    }
  end
end
