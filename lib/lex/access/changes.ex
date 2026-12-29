defmodule Lex.Access.Changes do
  @moduledoc "Notify each account of the spaces affected by a grant change."

  def subscribe(scope) do
    Phoenix.PubSub.subscribe(Lex.PubSub, topic(scope.user.id))
  end

  @doc "Commit grant changes before notifying the affected accounts."
  @spec apply_changes((-> [{String.t(), String.t()}])) :: :ok | {:error, term()}
  def apply_changes(fun) do
    case Lex.Repo.transaction(fun) do
      {:ok, pairs} -> publish(pairs)
      {:error, reason} -> {:error, reason}
    end
  end

  def publish(pairs) do
    pairs
    |> Enum.uniq()
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.each(fn {user_id, space_ids} ->
      Phoenix.PubSub.broadcast(Lex.PubSub, topic(user_id), {__MODULE__, space_ids})
    end)
  end

  defp topic(user_id), do: "account:access:#{user_id}"
end
