defmodule Lex.RateLimiterTest do
  use ExUnit.Case, async: true

  alias Lex.RateLimiter

  test "concurrent callers wait between requests for the same service" do
    key = make_ref()
    started = System.monotonic_time(:millisecond)

    tasks = for _ <- 1..3, do: Task.async(fn -> RateLimiter.wait(key, 30) end)

    assert Task.await_many(tasks) == [:ok, :ok, :ok]
    assert System.monotonic_time(:millisecond) - started >= 60
  end

  test "a late caller rechecks permission after another caller goes first" do
    key = make_ref()
    interval = 100
    assert :ok = RateLimiter.wait(key, interval)
    delayed = Task.async(fn -> RateLimiter.wait(key, interval) end)
    Process.sleep(15)
    :erlang.suspend_process(delayed.pid)

    try do
      Process.sleep(2 * interval)
      started = System.monotonic_time(:millisecond)
      assert :ok = RateLimiter.wait(key, interval)
      :erlang.resume_process(delayed.pid)
      assert :ok = Task.await(delayed)
      assert System.monotonic_time(:millisecond) - started >= interval
    after
      if Process.alive?(delayed.pid), do: Task.shutdown(delayed, :brutal_kill)
    end
  end

  test "a wait beyond five seconds is rejected without blocking other services" do
    key = make_ref()
    assert :ok = RateLimiter.wait(key, 10_000)
    assert :timeout = RateLimiter.wait(key, 10_000)
    assert :ok = RateLimiter.wait(make_ref(), 10_000)
  end
end
