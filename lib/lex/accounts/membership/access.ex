defmodule Lex.Accounts.Membership.Access do
  require Ash.Query

  alias Lex.Accounts.Membership
  alias Lex.Accounts.Privilege
  alias Lex.Accounts.Space
  alias Lex.Scope

  def effective_privileges(%Scope{} = scope) do
    cond do
      !Scope.active_member?(scope) -> []
      Scope.space_owner?(scope) -> Privilege.values()
      true -> scope.membership.privileges
    end
  end

  def effective_privileges(_scope), do: []

  def can?(scope, privilege) do
    privilege in effective_privileges(scope)
  end

  def can_edit_page?(
        %Scope{space: %Space{}, user: %{id: user_id}} = scope,
        %Membership{} = profile
      ) do
    privileges = effective_privileges(scope)

    profile.space_id == scope.space.id and
      (:edit_all_member_pages in privileges or
         (profile.user_id == user_id and :edit_own_member_page in privileges))
  end

  def can_edit_page?(%Scope{}, _membership), do: false

  def fetch_scope(user, space_id) do
    with {:ok, %Membership{} = membership} <- get_membership(user.id, space_id),
         {:ok, space} <- Space |> Ash.get(space_id, authorize?: false) do
      {:ok, %Scope{user: user, membership: membership, space: space}}
    end
  end

  def check_active_member(actor_id, space_id) do
    with {:ok, membership} <- get_membership(actor_id, space_id) do
      {:ok, match?(%Membership{status: :active}, membership)}
    end
  end

  def check_privilege(user, space_id, privilege) do
    case user |> fetch_scope(space_id) do
      {:ok, %Scope{} = scope} -> {:ok, scope |> can?(privilege)}
      {:ok, nil} -> {:ok, false}
      {:error, _reason} = error -> error
    end
  end

  def check_owner(user_id, space_id) do
    Space
    |> Ash.get(space_id, authorize?: false)
    |> case do
      {:ok, %{owner_id: ^user_id}} -> {:ok, true}
      {:ok, _space} -> {:ok, false}
      {:error, error} -> {:error, error}
    end
  end

  defp get_membership(user_id, space_id) do
    Membership
    |> Ash.Query.filter(user_id == ^user_id)
    |> Ash.read_one(authorize?: false, tenant: space_id)
  end
end
