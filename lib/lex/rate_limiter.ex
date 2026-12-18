defmodule Lex.RateLimiter do
  use GenServer

  alias Lex.RateLimiter

  @max_wait_ms 5_000

  def start_link(_opts), do: GenServer.start_link(RateLimiter, %{}, name: RateLimiter)

  @doc """
  Waits up to five seconds for permission to dispatch a request on this node.
  Returns :ok or :timeout. Only the calling process sleeps.
  """
  def wait(key, interval_ms) when is_integer(interval_ms) and interval_ms > 0 do
    deadline = System.monotonic_time(:millisecond) + @max_wait_ms
    acquire(key, interval_ms, deadline)
  end

  defp acquire(key, interval_ms, deadline) do
    case GenServer.call(RateLimiter, {key, interval_ms, deadline}) do
      {:wait, delay} ->
        Process.sleep(delay)
        acquire(key, interval_ms, deadline)

      result ->
        result
    end
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_call({key, interval_ms, deadline}, _from, next_allowed) do
    now = System.monotonic_time(:millisecond)
    available_at = Map.get(next_allowed, key, now)

    cond do
      now > deadline or available_at > deadline ->
        {:reply, :timeout, next_allowed}

      now < available_at ->
        {:reply, {:wait, available_at - now}, next_allowed}

      true ->
        {:reply, :ok, Map.put(next_allowed, key, now + interval_ms)}
    end
  end
end
