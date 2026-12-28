defmodule LexWeb.AccountLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.Identities
  alias Lex.Accounts.Space

  test "requires a signed-in user", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/sign-in"}}} = live(conn, ~p"/account")
  end

  describe "signed in" do
    setup :authenticate

    test "linking returns to Account and keeps the Telegram callback page available", %{
      conn: conn
    } do
      assert {:error, {:redirect, %{to: "/account"}}} = live(conn, ~p"/sign-in")
      {:ok, callback, _} = live(conn, ~p"/sign-in?state=pending")
      assert has_element?(callback, "a[href='/account']")
      refute has_element?(callback, "form[action='/login/telegram']")
      failed = get(conn, ~p"/login/google/callback?state=unknown")
      assert redirected_to(failed) == ~p"/account"
    end

    test "has a private account before joining a space and keeps controls off Home", %{conn: conn} do
      {:ok, view, _} = live(conn, ~p"/account")
      assert has_element?(view, "#linked-accounts")
      {:ok, home, _} = live(conn, ~p"/")
      refute has_element?(home, "a[href='/sign-in']")
      refute has_element?(home, "a[href='/account']")
    end

    test "shows the navbar entry and only the user's identities", %{
      conn: conn,
      current_user: user
    } do
      create_scope("Book Club", user)
      other = create_scope("Private Space", create_user("Someone else"))
      {:ok, _} = Identities.resolve(:telegram, %{"sub" => 123}, user, 1)
      {:ok, _} = Identities.resolve(:telegram, %{"sub" => 999}, other.user, 1)
      {:ok, space, _} = live(conn, ~p"/book-club")
      assert has_element?(space, "a[href='/account']", "Account")
      {:ok, view, _} = live(conn, ~p"/account")
      assert has_element?(view, "main", "Telegram ID 123")
      refute has_element?(view, "main", "Telegram ID 999")
    end

    test "reserves the account path on creation and update", %{current_user: user} do
      scope = %Lex.Scope{user: user}

      for name <- ["account", "Account", "!!ACCOUNT!!"] do
        assert {:error, _} = Space.create(%{name: name}, scope: scope)
      end

      space = Space.create!(%{name: "Account Notes"}, scope: scope)
      assert {:error, _} = Ash.update(space, %{slug: "account"}, scope: scope)
      assert {:error, _} = Ash.update(space, %{name: "Account"}, scope: scope)
    end
  end
end
