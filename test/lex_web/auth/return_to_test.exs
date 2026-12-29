defmodule LexWeb.Auth.ReturnToTest do
  use ExUnit.Case, async: true

  alias LexWeb.Auth.ReturnTo

  test "unsafe destinations fall back to Home and are removed from the session" do
    for path <- [
          "https://evil.example",
          "//evil.example",
          "/\\evil.example",
          "/\t/evil.example",
          "/%09/evil.example",
          "/account\r\nLocation: //evil.example"
        ] do
      conn = Phoenix.ConnTest.build_conn() |> Plug.Test.init_test_session(return_to: path)
      assert {conn, "/"} = ReturnTo.take(conn)
      refute Plug.Conn.get_session(conn, :return_to)
    end
  end
end
