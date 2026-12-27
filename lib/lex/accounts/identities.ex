defmodule Lex.Accounts.Identities do
  alias Lex.Accounts.{User, ExternalIdentity}
  alias Lex.Repo
  require Ash.Query

  def resolve(provider, %{"sub" => subject} = claims, actor, timestamp)
      when is_integer(subject) or (is_binary(subject) and subject != "") do
    Repo.transaction(fn ->
      identity =
        ExternalIdentity
        |> Ash.Query.filter(provider == ^provider and subject == ^to_string(subject))
        |> Ash.Query.lock("FOR UPDATE")
        |> Ash.read_one!(authorize?: false)

      if identity && actor && identity.user_id != actor.id, do: Repo.rollback(:already_linked)

      if identity && timestamp && identity.last_telegram_timestamp >= timestamp,
        do: Repo.rollback(:replay)

      attrs = %{
        name: claims["name"] || claims["given_name"],
        avatar_url: claims["picture"],
        email: claims["email"],
        email_verified: claims["email_verified"] in [true, "true"],
        last_authenticated_at: DateTime.utc_now(),
        last_telegram_timestamp: timestamp
      }

      result =
        if identity do
          Ash.update(identity, attrs, authorize?: false)
        else
          user = actor || Ash.create!(User, %{}, action: :register, authorize?: false)

          Ash.create(
            ExternalIdentity,
            Map.merge(attrs, %{user_id: user.id, provider: provider, subject: to_string(subject)}),
            authorize?: false
          )
        end

      case result do
        {:ok, record} -> Ash.get!(User, record.user_id, authorize?: false)
        {:error, _} -> Repo.rollback(:identity_conflict)
      end
    end)
  end

  def resolve(_, _, _, _), do: {:error, :missing_subject}
end
