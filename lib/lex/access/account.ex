defmodule Lex.Access.Account do
  @moduledoc "Private account details for the signed-in user across their current spaces."

  alias Lex.Access.Grant
  alias Lex.Access.SpaceSource
  alias Lex.Accounts.ExternalIdentity
  alias Lex.Accounts.User
  alias Lex.Scope
  require Ash.Query

  def identities(%Scope{user: %User{id: id}} = scope) do
    ExternalIdentity
    |> Ash.Query.filter(user_id == ^id)
    |> Ash.Query.select([:provider, :name, :email, :email_verified, :subject])
    |> Ash.read!(scope: scope)
    |> Map.new(&{&1.provider, &1})
  end

  def spaces(%Scope{user: %User{id: id} = user} = scope) do
    memberships = Ash.load!(user, [memberships: :space], scope: scope).memberships
    ids = Enum.map(memberships, & &1.space_id)
    direct = direct_access(id, ids)
    groups = telegram_access(id, ids)

    for membership <- memberships do
      space = membership.space

      %{
        space: space,
        display_name: membership.display_name,
        onboarding?: membership.status == :invited,
        owner?: space.owner_id == id,
        direct: Map.get(direct, space.id, []),
        groups: Map.get(groups, space.id, [])
      }
    end
  end

  # Internal grant reads must be restricted to the actor and their current memberships.
  defp direct_access(user_id, ids) do
    Grant
    |> Ash.Query.filter(user_id == ^user_id and space_id in ^ids and is_nil(revoked_at))
    |> Ash.Query.load(:whitelisted_email)
    |> Ash.read!(authorize?: false)
    |> Enum.group_by(& &1.space_id, fn
      %{whitelisted_email: nil} -> :manual
      %{whitelisted_email: entry} -> {:google, to_string(entry.email)}
    end)
  end

  defp telegram_access(user_id, ids) do
    cutoff = Lex.Access.cutoff()

    SpaceSource
    |> Ash.Query.filter(
      space_id in ^ids and is_nil(disabled_at) and source.available and
        is_nil(source.disabled_at) and
        exists(
          source.grants,
          user_id == ^user_id and is_nil(revoked_at) and last_verified_at > ^cutoff
        )
    )
    |> Ash.Query.load(:source)
    |> Ash.read!(authorize?: false)
    |> Enum.sort_by(& &1.source.title)
    |> Enum.group_by(& &1.space_id, & &1.source.title)
  end
end
