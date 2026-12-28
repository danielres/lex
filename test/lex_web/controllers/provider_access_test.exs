defmodule LexWeb.ProviderAccessTest do
  use LexWeb.ConnCase
  import Phoenix.LiveViewTest

  alias Lex.Access.{WhitelistedEmails, Source}
  alias Lex.Access.Telegram.Groups
  alias Lex.Accounts.{Identities, Membership}

  test "rejects a callback without an outstanding login", %{conn: conn} do
    conn = post(conn, "/login/telegram/callback", %{"state" => "unknown", "telegram" => %{}})
    assert redirected_to(conn) == "/sign-in"
    refute get_session(conn, "user_token")
  end

  test "rejects bot events without the configured secret", %{conn: conn} do
    conn = post(conn, "/webhooks/telegram", %{"update_id" => 1})
    assert conn.status == 403
  end

  test "a non-owner cannot attach a group or take over an external identity" do
    owner = create_scope()
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 777}, nil, 1)

    assert {:error, :already_linked} =
             Identities.resolve(:telegram, %{"sub" => 777}, owner.user, 2)

    outsider = %{owner | user: user, membership: nil}

    source =
      Ash.create!(Source, %{subject: "777", title: "Group", provider: :telegram, available: true},
        authorize?: false
      )

    assert {:error, :forbidden} = Groups.connect(outsider, source.id)
    assert {:error, :forbidden} = Groups.disconnect(outsider, source.id)
  end

  test "removing the final whitelisted email removes a connected member", %{conn: conn} do
    owner = create_scope()
    claims = %{"sub" => "google-guest", "email" => "guest@example.org", "email_verified" => true}
    {:ok, guest} = Identities.resolve(:google, claims, nil, nil)
    assert :ok = WhitelistedEmails.add(owner, claims["email"])
    [entry] = WhitelistedEmails.list(owner)
    scope = %Lex.Scope{space: owner.space, user: guest}
    {:ok, pending} = Membership.get(scope)
    {:ok, _} = Membership.accept(scope, pending, "Local name")
    {:ok, view, _} = conn |> log_in_user(guest) |> live(~p"/test-space/members")
    assert :ok = WhitelistedEmails.remove(owner, entry.id)
    assert_redirect(view, ~p"/")
    assert {:ok, nil} = Membership.get(scope)
  end
end
