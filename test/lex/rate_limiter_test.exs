defmodule Lex.RateLimiterTest do
  use ExUnit.Case, async: true

  alias Lex.RateLimiter

  test "concurrent callers reserve separate slots for the same service" do
    key = make_ref()
    started = System.monotonic_time(:millisecond)

    tasks = for _ <- 1..3, do: Task.async(fn -> RateLimiter.wait(key, 30) end)

    assert Task.await_many(tasks) == [:ok, :ok, :ok]
    assert System.monotonic_time(:millisecond) - started >= 60
  end

  test "a wait beyond five seconds is rejected without blocking other services" do
    key = make_ref()
    assert :ok = RateLimiter.wait(key, 10_000)
    assert :timeout = RateLimiter.wait(key, 10_000)
    assert :ok = RateLimiter.wait(make_ref(), 10_000)
  end
end
