defmodule LexWeb.AccountLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Access.Source
  alias Lex.Access.SpaceSource
  alias Lex.Access.Telegram.Sync
  alias Lex.Access.WhitelistedEmails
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
      assert has_element?(callback, "[data-testid='telegram-callback']")
      failed = get(conn, ~p"/login/google/callback?state=unknown")
      assert redirected_to(failed) == ~p"/account"
    end

    test "has a private account before joining a space and keeps controls off Home", %{conn: conn} do
      {:ok, view, _} = live(conn, ~p"/account")
      assert has_element?(view, "#linked-accounts")
      assert has_element?(view, "#account-spaces")
      {:ok, home, _} = live(conn, ~p"/")
      refute has_element?(home, "a[href='/sign-in']")
      assert has_element?(home, "[data-testid=account]")
    end

    test "shows the navbar entry and only the user's identities and memberships", %{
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
      assert has_element?(view, "a[href='/book-club']", "Owner")
      refute has_element?(view, "a[href='/private-space']")
    end

    test "removes a Telegram source while a whitelisted email keeps the space visible", %{
      conn: conn,
      current_user: user
    } do
      owner = create_scope("Garden", create_user("Owner"))
      claims = %{"sub" => "google-id", "email" => "guest@example.org", "email_verified" => true}
      :ok = WhitelistedEmails.add(owner, claims["email"])
      {:ok, _} = Identities.resolve(:google, claims, user, nil)
      {:ok, _} = Identities.resolve(:telegram, %{"sub" => 123}, user, 1)
      identity = Sync.identity(user.id)

      source =
        Ash.create!(
          Source,
          %{
            provider: :telegram,
            subject: "-12",
            title: "Friends",
            bot_role: :administrator,
            claimed_at: DateTime.utc_now()
          },
          authorize?: false
        )

      Ash.create!(
        SpaceSource,
        %{source_id: source.id, space_id: owner.space.id, connected_by_user_id: owner.user.id},
        authorize?: false
      )

      :ok = Sync.observe(source, identity, {1, 1}, :member)
      {:ok, view, _} = live(conn, ~p"/account")
      assert has_element?(view, "a[href='/garden']", "Friends")
      :ok = Sync.observe(source, identity, {1, 2}, :absent)
      refute has_element?(view, "a[href='/garden']", "Friends")
      assert has_element?(view, "a[href='/garden']", "guest@example.org")
      [entry] = WhitelistedEmails.list(owner)
      :ok = WhitelistedEmails.remove(owner, entry.id)
      refute has_element?(view, "a[href='/garden']")
      assert has_element?(view, "#linked-accounts")
    end

    test "spaces cannot claim top-level routes on creation or update", %{current_user: user} do
      scope = %Lex.Scope{user: user}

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
end
