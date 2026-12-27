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

  test "accepts a signed subject and passes the verified timestamp to the resolver" do
    token = "123456:example"
    now = System.system_time(:second)
    data = "auth_date=#{now}\nfirst_name=Ada\nid=42"

    hash =
      :crypto.mac(:hmac, :sha256, :crypto.hash(:sha256, token), data)
      |> Base.encode16(case: :lower)

    params = %{"auth_date" => to_string(now), "first_name" => "Ada", "id" => "42", "hash" => hash}
    assert {:ok, %{"sub" => 42}, ^now} = Strategy.verify_login(params, token)
    assert {:error, _} = Strategy.verify_login(Map.put(params, "id", "43"), token)
    assert {:error, _} = Strategy.verify_login(params, token, now + 301)
  end
end
