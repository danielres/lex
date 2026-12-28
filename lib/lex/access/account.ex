defmodule Lex.Access.Account do
  @moduledoc "Private account details for the signed-in user across their current spaces."

  alias Lex.Access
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

  def available_spaces(%Scope{user: user} = scope) do
    user_id = user.id

    memberships =
      Ash.load!(user, :memberships, scope: scope).memberships
      |> Map.new(&{&1.space_id, &1})

    user_id
    |> Access.eligible_spaces()
    |> Ash.Query.filter(not exists(memberships, user_id == ^user_id and status == :disabled))
    |> Ash.Query.sort(:name)
    |> Ash.read!()
    |> Enum.map(fn space ->
      membership = memberships[space.id]

      %{
        space: space,
        onboarding?: is_nil(membership) or membership.status == :invited,
        display_name: membership && membership.display_name
      }
    end)
  end

  def spaces(%Scope{user: %User{id: id}} = scope) do
    entries = available_spaces(scope)
    ids = Enum.map(entries, & &1.space.id)
    direct = direct_access(id, ids)
    groups = telegram_access(id, ids)

    for entry <- entries do
      space = entry.space

      Map.merge(entry, %{
        owner?: space.owner_id == id,
        direct: Map.get(direct, space.id, []),
        groups: Map.get(groups, space.id, [])
      })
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
    current = Access.current_source_grant()
    available = Access.available_link()

    SpaceSource
    |> Ash.Query.filter(
      space_id in ^ids and ^available and
        exists(
          source.grants,
          user_id == ^user_id and ^current
        )
    )
    |> Ash.Query.load(:source)
    |> Ash.read!(authorize?: false)
    |> Enum.sort_by(& &1.source.title)
    |> Enum.group_by(& &1.space_id, & &1.source.title)
  end
end
