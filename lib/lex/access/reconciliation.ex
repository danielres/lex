defmodule Lex.Access.Reconciliation do
  @moduledoc "Reconcile memberships when eligibility changes and publish membership notifications after commit."
  alias Lex.Accounts.Membership
  require Ash.Query

  @doc """
  Apply grant changes and reconcile the returned user and space ID pairs
  in one transaction. Publish notifications only after the commit.
  """
  @spec apply_changes((-> [{String.t(), String.t()}])) :: :ok | {:error, term()}
  def apply_changes(fun) do
    case Lex.Repo.transaction(fn ->
           pairs = fun.() |> Enum.uniq() |> Enum.sort()

           notifications =
             Enum.flat_map(pairs, fn {user_id, space_id} -> reconcile(user_id, space_id) end)

           {notifications, pairs}
         end) do
      {:ok, {notifications, pairs}} ->
        Lex.Access.Changes.publish(pairs)
        Ash.Notifier.notify(notifications)
        :ok

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp reconcile(user_id, space_id) do
    Lex.Accounts.User
    |> Ash.Query.filter(id == ^user_id)
    |> Ash.Query.lock("FOR UPDATE")
    |> Ash.read_one!(authorize?: false)

    membership =
      Membership
      |> Ash.Query.filter(user_id == ^user_id)
      |> Ash.read_one!(tenant: space_id, authorize?: false)

    state = Lex.Access.status(user_id, space_id)

    case transition(membership, state) do
      :none ->
        []

      :create ->
        {_, notifications} =
          Ash.create!(Membership, %{user_id: user_id},
            action: :provision,
            tenant: space_id,
            authorize?: false,
            return_notifications?: true
          )

        notifications

      attrs ->
        {_, notifications} =
          Ash.update!(membership, attrs,
            action: :reconcile,
            tenant: space_id,
            authorize?: false,
            return_notifications?: true
          )

        notifications
    end
  end

  def transition(nil, :eligible), do: :create
  def transition(nil, _), do: :none
  def transition(%{status: status}, _) when status in [:disabled, :declined], do: :none

  def transition(member, eligibility) do
    status =
      case eligibility do
        :eligible -> if member.onboarding_required, do: :invited, else: :active
        :unverified -> :unverified
        :lost -> :inactive
      end

    cond do
      member.status == status -> :none
      status == :inactive -> %{status: status, privileges: Membership.default_privileges()}
      true -> %{status: status}
    end
  end
end
