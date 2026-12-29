defmodule LexWeb.AdminLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.Membership
  alias Lex.Wiki.Page

  setup :authenticate

  setup %{current_user: current_user} do
    {:ok, scope: create_scope("Test Space", current_user)}
  end

  test "the whitelist shows when a matched account joins", %{conn: conn, scope: owner} do
    enable_google_auth()
    email = "guest@example.org"
    claims = %{"sub" => "google-1", "email" => email, "email_verified" => true}
    :ok = Lex.Access.WhitelistedEmails.add(owner, email)
    assert [%{joined?: false}] = Lex.Access.WhitelistedEmails.invitations(owner)
    {:ok, guest} = Lex.Accounts.Identities.resolve(:google, claims, nil, nil)
    {:ok, view, _} = live(conn, ~p"/test-space/admin")
    assert has_element?(view, "[data-testid=invitation-status]", "Invited")
    scope = %Lex.Scope{space: owner.space, user: guest}
    {:ok, member} = Membership.join(scope, "Guest")
    assert has_element?(view, "[data-testid=invitation-status]", "Joined")
    {:ok, _} = Membership.disable(owner, member)
    assert [%{joined?: true}] = Lex.Access.WhitelistedEmails.invitations(owner)
    assert [] = Lex.Access.WhitelistedEmails.invitations(scope)
  end

  test "the owner can add and remove a whitelisted email without a user directory", %{conn: conn} do
    enable_google_auth()
    set_test_env("TELEGRAM_BOT_TOKEN", "")
    {:ok, view, _} = live(conn, ~p"/test-space/admin")
    refute has_element?(view, "[data-testid=telegram-groups]")
    assert has_element?(view, "[data-testid=whitelist-email]")

    view
    |> form("[data-testid=whitelist-email]", whitelisted_email: %{email: "guest@example.org"})
    |> render_submit()

    assert has_element?(view, "[data-testid=whitelisted-email]", "guest@example.org")
    view |> element("[data-testid=remove-email]") |> render_click()
    refute has_element?(view, "[data-testid=whitelisted-email]", "guest@example.org")
  end

  def check("-11", "777"), do: :creator
  def check("-12", "777"), do: :unknown
  def check(_, _), do: :member

  test "Access discovers groups on mount and after bot updates", %{conn: conn, current_user: user} do
    set_test_env("GOOGLE_CLIENT_ID", "")
    set_test_env("TELEGRAM_BOT_TOKEN", "123456:example")
    previous = Application.fetch_env(:lex, :telegram_provider)
    Application.put_env(:lex, :telegram_provider, __MODULE__)

    on_exit(fn ->
      case previous do
        {:ok, provider} -> Application.put_env(:lex, :telegram_provider, provider)
        :error -> Application.delete_env(:lex, :telegram_provider)
      end
    end)

    {:ok, _} = Lex.Accounts.Identities.resolve(:telegram, %{"sub" => 777}, user, 1)
    assert :ok = set_bot_role(-12, "Unverified", "member")
    assert :ok = set_bot_role(-13, "Not mine", "administrator")
    {:ok, view, _} = live(conn, ~p"/test-space/admin")
    render_async(view)
    refute has_element?(view, "[data-testid=whitelist-email]")
    assert has_element?(view, "[data-testid=discovery-incomplete]")
    refute has_element?(view, "[data-testid=connect]")

    assert :ok = set_bot_role(-11, "My group", "member")
    render_async(view)
    assert has_element?(view, "[data-testid=telegram-groups]", "My group")
    assert has_element?(view, "[data-testid=telegram-bot-role]", "Member")
    assert has_element?(view, "[data-testid=connect]")
    refute has_element?(view, "[data-testid=telegram-groups]", "Not mine")
    refute has_element?(view, "[data-testid=telegram-groups]", "Unverified")
    view |> element("[data-testid=connect]") |> render_click()
    render_async(view)
    refute has_element?(view, "[data-testid=connect]")

    assert :ok = set_bot_role(-11, "My group", "administrator")
    render_async(view)
    assert has_element?(view, "[data-testid=telegram-bot-role]", "Administrator")

    assert :ok = set_bot_role(-11, "My group", "left")
    render_async(view)
    assert has_element?(view, "[data-testid=telegram-bot-role]", "Unavailable")

    assert :ok = set_bot_role(-11, "My group", "member")
    render_async(view)
    assert has_element?(view, "[data-testid=telegram-bot-role]", "Member")

    view |> element("[data-testid=disconnect]") |> render_click()
    render_async(view)
    assert has_element?(view, "[data-testid=connect]")
  end

  defp set_bot_role(id, title, role) do
    Lex.Access.Telegram.Bot.receive_update(%{
      "update_id" => System.unique_integer([:positive, :monotonic]),
      "my_chat_member" => %{
        "date" => 1,
        "chat" => %{"id" => id, "title" => title, "type" => "supergroup"},
        "new_chat_member" => %{"status" => role}
      }
    })
  end

  test "members cannot open either admin tab", %{conn: conn, scope: scope} do
    member = create_user("Regular Member")
    member_scope = grant_access(scope, member)
    {:ok, _} = Membership.join(member_scope, "Regular Profile")
    conn = conn |> recycle() |> log_in_user(member)

    for path <- [~p"/test-space/admin", ~p"/test-space/admin/privileges"] do
      assert {:error, {:redirect, %{to: "/test-space/members"}}} = live(conn, path)
    end
  end

  test "renders the owner and privilege controls", %{
    conn: conn,
    scope: scope
  } do
    {:ok, view, _html} = live(conn, ~p"/test-space/admin/privileges")

    refute has_element?(view, "[data-testid=whitelist-email]")
    assert has_element?(view, "[data-testid='membership']", scope.membership.display_name)
    assert has_element?(view, "[data-testid='membership'] [data-testid='membership-privilege']")
  end

  test "the owner can change privileges and membership lifecycle", %{conn: conn, scope: scope} do
    member = create_user("Managed Member")
    member_scope = scope |> grant_access(member)
    {:ok, membership} = member_scope |> Membership.join("Managed Profile")

    {:ok, view, _html} = live(conn, ~p"/test-space/admin/privileges")

    view
    |> element(
      "[data-testid='membership-privilege'][phx-value-membership_id='#{membership.id}'][phx-value-privilege='edit_own_member_page']"
    )
    |> render_click()

    assert {:ok, membership} = scope |> Membership.get(membership.id)
    assert membership.privileges == []
    refute Page.Host.can_edit_page?(%{member_scope | membership: membership}, membership)

    view
    |> element("[data-testid='disable-member'][phx-value-membership_id='#{membership.id}']")
    |> render_click()

    assert {:ok, membership} = scope |> Membership.get(membership.id)
    assert membership.status == :disabled

    view
    |> element("[data-testid='enable-member'][phx-value-membership_id='#{membership.id}']")
    |> render_click()

    assert {:ok, membership} = scope |> Membership.get(membership.id)
    assert membership.status == :active
    assert membership.privileges == []
  end
end
