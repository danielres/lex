defmodule Lex.Accounts.SpaceTest do
  use Lex.DataCase

  alias Lex.Accounts.Space
  alias Lex.Scope

  test "spaces cannot claim top-level routes on creation or update" do
    scope = %Scope{user: create_user()}

    space = Space.create!(%{name: "Account Notes"}, scope: scope)

    for name <- [
          "account",
          "!!ACCOUNT!!",
          "Sign In",
          "!!SIGN-in!!",
          "Sign   In",
          "Sign Out",
          "Ash TypeScript"
        ] do
      assert {:error, _} = Space.create(%{name: name}, scope: scope)
      assert {:error, _} = Ash.update(space, %{name: name}, scope: scope)
    end

    for slug <- ~w(account ash-typescript sign-in SIGN-IN sign-out) do
      assert {:error, _} = Ash.update(space, %{slug: slug}, scope: scope)
    end

    assert {:ok, _} =
             Ash.update(space, %{name: "Sign In Notes", slug: "sign-in-notes"}, scope: scope)
  end
end
