defmodule Lex.Access.Reconciliation do
  @moduledoc "Reconcile memberships when eligibility changes and publish membership notifications after commit."
  alias Lex.Accounts.Membership
  require Ash.Query

  def subscribe(%Lex.Scope{user: %{id: id}}) do
    Phoenix.PubSub.subscribe(Lex.PubSub, "account:access:#{id}")
  end

  def transaction(fun) do
    case Lex.Repo.transaction(fn ->
           pairs = fun.() |> Enum.uniq() |> Enum.sort()
           notifications = Enum.flat_map(pairs, fn {uid, sid} -> reconcile(uid, sid) end)
           {notifications, Enum.map(pairs, &elem(&1, 0)) |> Enum.uniq()}
         end) do
      {:ok, {notifications, user_ids}} ->
        # A grant can change without changing membership status.
        for id <- user_ids do
          Phoenix.PubSub.broadcast(Lex.PubSub, "account:access:#{id}", {__MODULE__, :changed})
        end

        Ash.Notifier.notify(notifications)
        :ok

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp reconcile(uid, sid) do
    Lex.Accounts.User
    |> Ash.Query.filter(id == ^uid)
    |> Ash.Query.lock("FOR UPDATE")
    |> Ash.read_one!(authorize?: false)

    membership =
      Membership
      |> Ash.Query.filter(user_id == ^uid)
      |> Ash.read_one!(tenant: sid, authorize?: false)

    state = Lex.Access.status(uid, sid)

    case transition(membership, state) do
      :none ->
        []

      :create ->
        {_, notifications} =
          Ash.create!(Membership, %{user_id: uid},
            action: :provision,
            tenant: sid,
            authorize?: false,
            return_notifications?: true
          )

        notifications

      attrs ->
        {_, notifications} =
          Ash.update!(membership, attrs,
            action: :reconcile,
            tenant: sid,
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
        :eligible -> if member.slug, do: :active, else: :invited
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
