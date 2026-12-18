defmodule Lex.RateLimiter do
  use GenServer

  alias Lex.RateLimiter

  @max_wait_ms 5_000

  def start_link(_opts), do: GenServer.start_link(RateLimiter, %{}, name: RateLimiter)

  @doc """
  Reserves a slot for a shared service key on this node and waits in the caller.
  Returns :timeout without reserving if the next slot is over five seconds away.
  """
  def wait(key, interval_ms) when is_integer(interval_ms) and interval_ms > 0 do
    deadline = System.monotonic_time(:millisecond) + @max_wait_ms

    case GenServer.call(RateLimiter, {key, interval_ms, deadline}) do
      {:ok, slot} ->
        delay = slot - System.monotonic_time(:millisecond)
        if delay > 0, do: Process.sleep(delay)
        :ok

      :timeout ->
        :timeout
    end
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_call({key, interval_ms, deadline}, _from, next_slots) do
    now = System.monotonic_time(:millisecond)
    slot = max(now, Map.get(next_slots, key, now))

    if slot <= deadline do
      {:reply, {:ok, slot}, Map.put(next_slots, key, slot + interval_ms)}
    else
      {:reply, :timeout, next_slots}
    end
  end
end
