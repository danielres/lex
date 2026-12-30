defmodule Lex.Access.Telegram.SyncTest do
  use ExUnit.Case, async: true
  alias Lex.Access.Telegram.Sync

  test "honors provider backoff and resets failures on verification" do
    assert {60, 1} = Sync.interval(:unknown, 0)
    assert {300, 2} = Sync.interval(:unknown, 1)
    assert {900, 3} = Sync.interval(:unknown, 2)
    assert {1200, 1} = Sync.interval({:retry, 1200}, 0)
    assert {900, 0} = Sync.interval(:member, 4)
    assert {nil, 0} = Sync.interval(:absent, 4)
  end
end
