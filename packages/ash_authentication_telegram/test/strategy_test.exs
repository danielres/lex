defmodule AshAuthenticationTelegram.StrategyTest do
  use ExUnit.Case, async: true
  alias AshAuthenticationTelegram.Strategy

  test "rejects stale, future, malformed and unsigned callbacks" do
    for date <- ["1", "2000", "abc", nil, "999"] do
      assert {:error, _} =
               Strategy.verify_login(
                 %{"id" => "42", "hash" => String.duplicate("0", 64), "auth_date" => date},
                 "test",
                 1000
               )
    end
  end
end
