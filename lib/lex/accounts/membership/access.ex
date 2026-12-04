defmodule Lex.Accounts.Membership.Access do
  require Ash.Query

  alias Lex.Accounts.Membership
  alias Lex.Accounts.Privilege
  alias Lex.Accounts.Space
  alias Lex.Scope

  def available_privileges, do: Privilege.values()

  def effective_privileges(%Scope{} = scope) do
    cond do
      !Scope.active_member?(scope) -> []
      Scope.space_owner?(scope) -> available_privileges()
      true -> scope.membership.privileges
    end
  end

  def effective_privileges(_scope), do: []

  def can?(scope, privilege) do
    privilege in effective_privileges(scope)
  end

  def can_edit_page?(%Scope{} = scope, %Membership{} = membership) do
    Scope.active_member?(scope) and
      membership.status == :active and
      membership.space_id == scope.space.id and
      (membership.user_id == scope.user.id or Scope.space_owner?(scope))
  end

  def can_edit_page?(%Scope{}, _membership), do: false

  def active_scope(user, space_id) do
    with {:ok, %Membership{} = membership} <- get_active_membership(user.id, space_id),
         {:ok, space} <- Space |> Ash.get(space_id, authorize?: false) do
      {:ok, %Scope{user: user, membership: membership, space: space}}
    end
  end

  def check_active_member(actor_id, space_id) do
    actor_id
    |> get_active_membership(space_id)
    |> case do
      {:ok, nil} -> {:ok, false}
      {:ok, %Membership{}} -> {:ok, true}
      {:error, error} -> {:error, error}
    end
  end

  def check_privilege(actor_id, space_id, privilege) do
    actor_id
    |> get_active_membership(space_id)
    |> case do
      {:ok, nil} ->
        {:ok, false}

      {:ok, membership} ->
        membership |> check_membership_privilege(space_id, privilege)

      {:error, error} ->
        {:error, error}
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

  defp get_active_membership(user_id, space_id) do
    Membership
    |> Ash.Query.filter(user_id == ^user_id and status == :active)
    |> Ash.read_one(authorize?: false, tenant: space_id)
  end

  defp check_membership_privilege(membership, space_id, privilege) do
    membership.user_id
    |> check_owner(space_id)
    |> case do
      {:ok, true} -> {:ok, true}
      {:ok, false} -> {:ok, privilege in membership.privileges}
      {:error, error} -> {:error, error}
    end
  end
end
