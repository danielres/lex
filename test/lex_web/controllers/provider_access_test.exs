defmodule LexWeb.ProviderAccessTest do
  use LexWeb.ConnCase
  import Phoenix.LiveViewTest

  alias Lex.Access.{WhitelistedEmails, Source}
  alias Lex.Access.Telegram.Groups
  alias Lex.Accounts.{Identities, Membership}

  test "Google and Telegram can be enabled independently" do
    set_test_env("GOOGLE_CLIENT_ID", "client")
    set_test_env("GOOGLE_CLIENT_SECRET", "secret")
    set_test_env("TELEGRAM_BOT_TOKEN", "  ")

    assert {:ok, [client_id: "client", client_secret: "secret"]} =
             Lex.ProviderConfig.google_credentials()

    assert Lex.ProviderConfig.google_auth_enabled?()
    refute Lex.ProviderConfig.telegram_auth_enabled?()

    set_test_env("TELEGRAM_BOT_TOKEN", "123456:example")
    set_test_env("GOOGLE_CLIENT_SECRET", "")
    assert {:ok, "123456:example"} = Lex.ProviderConfig.telegram_bot_token()
    assert Lex.ProviderConfig.telegram_auth_enabled?()
    refute Lex.ProviderConfig.google_auth_enabled?()
  end

  test "a stale sign-in form cannot start linking an identity", %{conn: conn} do
    conn = conn |> log_in_user(create_user()) |> post("/login/telegram", %{})
    assert redirected_to(conn) == "/account"
    refute get_session(conn, :login)
    assert Phoenix.Flash.get(conn.assigns.flash, :error) =~ "session changed"
  end

  test "a link form belongs to the account that opened it", %{conn: conn} do
    params = %{"link_user_id" => create_user("Previous user").id}
    signed_out = post(conn, "/login/google", params)
    assert redirected_to(signed_out) == "/sign-in"
    refute get_session(signed_out, :login)
    assert Phoenix.Flash.get(signed_out.assigns.flash, :error) =~ "session changed"

    switched = conn |> log_in_user(create_user()) |> post("/login/google", params)
    assert redirected_to(switched) == "/account"
    refute get_session(switched, :login)
    assert Phoenix.Flash.get(switched.assigns.flash, :error) =~ "session changed"
  end

  test "shows progress while Telegram sign-in completes", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/sign-in?state=pending")
    assert has_element?(view, "[data-testid='telegram-callback']")
  end

  test "rejects a callback without an outstanding login", %{conn: conn} do
    conn = post(conn, "/login/telegram/callback", %{"state" => "unknown", "telegram" => %{}})
    assert redirected_to(conn) == "/sign-in"
    refute get_session(conn, "user_token")

    message = Phoenix.Flash.get(conn.assigns.flash, :error)
    {:ok, view, _} = live(recycle(conn), ~p"/sign-in")
    assert render(view) =~ message
  end

  test "sign-in remembers the latest space home and preserves filters", %{conn: conn} do
    conn = conn |> get("/account") |> recycle() |> get("/gardeners")
    assert get_session(conn, :return_to) == "/gardeners"

    destination = "/gardeners/items?filter=listing"
    conn = conn |> recycle() |> get(destination) |> recycle() |> get("/sign-in")
    assert get_session(conn, :return_to) == destination

    conn = complete_telegram_login(recycle(conn), %{})
    assert redirected_to(conn) == destination
    refute get_session(conn, :return_to)
  end

  test "an oversized destination replaces the previous one with Home", %{conn: conn} do
    conn =
      conn
      |> get("/account")
      |> recycle()
      |> get("/gardeners?filter=" <> String.duplicate("x", 1024))

    assert get_session(conn, :return_to) == "/"
  end

  test "linking Telegram preserves the signed-in user and returns to Account", %{conn: conn} do
    user = create_user()
    conn = complete_telegram_login(log_in_user(conn, user), %{"link_user_id" => user.id})
    assert redirected_to(conn) == "/account"
    assert Lex.Access.Telegram.Sync.identity(user.id).subject == "42"
    refute get_session(conn, :login)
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
      Ash.create!(
        Source,
        %{subject: "777", title: "Group", provider: :telegram, bot_role: :administrator},
        authorize?: false
      )

    assert {:error, :forbidden} = Groups.connect(outsider, source.id)
    assert {:error, :forbidden} = Groups.disconnect(outsider, source.id)
  end

  test "removing the final whitelisted email removes a connected member", %{conn: conn} do
    owner = create_scope()
    claims = %{"sub" => "google-guest", "email" => "guest@example.org", "email_verified" => true}
    assert :ok = WhitelistedEmails.add(owner, claims["email"])
    {:ok, guest} = Identities.resolve(:google, claims, nil, nil)
    [entry] = WhitelistedEmails.list(owner)
    scope = %Lex.Scope{space: owner.space, user: guest}
    assert {:ok, nil} = Membership.get(scope)
    {:ok, _} = Membership.join(scope, "Local name")
    {:ok, view, _} = conn |> log_in_user(guest) |> live(~p"/test-space/members")
    assert :ok = WhitelistedEmails.remove(owner, entry.id)
    assert_redirect(view, ~p"/")
    assert {:ok, nil} = Membership.get(scope)
  end

  defp complete_telegram_login(conn, form) do
    token = "123456:example"
    set_test_env("TELEGRAM_BOT_TOKEN", token)

    conn = post(conn, "/login/telegram", form)
    {:telegram, _, state} = get_session(conn, :login)
    conn = conn |> recycle() |> get("/sign-in?state=#{state}")

    now = System.system_time(:second)
    data = "auth_date=#{now}\nfirst_name=Ada\nid=42"

    hash =
      :crypto.mac(:hmac, :sha256, :crypto.hash(:sha256, token), data)
      |> Base.encode16(case: :lower)

    params = %{"id" => "42", "first_name" => "Ada", "auth_date" => to_string(now), "hash" => hash}

    post(recycle(conn), "/login/telegram/callback", %{"state" => state, "telegram" => params})
  end
end
