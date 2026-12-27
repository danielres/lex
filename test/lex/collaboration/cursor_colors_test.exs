defmodule Lex.Collaboration.CursorColorsTest do
  use ExUnit.Case, async: true
  alias Lex.Collaboration.CursorColors

  test "four simultaneous sessions are a quarter turn apart" do
    server = start_supervised!({CursorColors, name: nil})
    supervisor = start_supervised!(Task.Supervisor)
    parent = self()

    hues =
      for _ <- 1..4 do
        {:ok, pid} =
          Task.Supervisor.start_child(supervisor, fn ->
            send(parent, {self(), CursorColors.acquire("doc", server)})

            receive do
              :stop -> :ok
            end
          end)

        assert_receive {^pid, hue}
        hue
      end

    [a, b, c, d] = Enum.sort(hues)
    assert [b - a, c - b, d - c] == [90, 90, 90]
  end
end
