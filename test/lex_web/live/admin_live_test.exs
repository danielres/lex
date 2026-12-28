defmodule LexWeb.AdminLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.Membership
  alias Lex.Wiki.Page

  setup :authenticate

  setup %{current_user: current_user} do
    {:ok, scope: create_scope("Test Space", current_user)}
  end

  test "the owner can add and remove a whitelisted email without a user directory", %{conn: conn} do
    {:ok, view, _} = live(conn, ~p"/test-space/admin")
    assert has_element?(view, "nav[aria-label=Admin] a[aria-current=page]", "Access")

    assert has_element?(
             view,
             "nav[aria-label=Admin] a[href='/test-space/admin/privileges']",
             "Privileges"
           )

    assert has_element?(view, "h2", "Telegram groups")
    assert has_element?(view, "#discover-groups")
    refute has_element?(view, "#memberships-list")
    assert has_element?(view, "h2", "Whitelisted email addresses")
    assert has_element?(view, "#add-whitelisted-email", "Add")

    view
    |> form("#whitelist-email", whitelisted_email: %{email: "guest@example.org"})
    |> render_submit()

    assert has_element?(view, "[id^=whitelisted-email-] span", "guest@example.org")
    view |> element("button[id^=remove-email-]", "Remove") |> render_click()
    refute has_element?(view, "[id^=whitelisted-email-] span", "guest@example.org")
  end

  test "members cannot open either admin tab", %{conn: conn, scope: scope} do
    member = create_user("Regular Member")
    {:ok, invitation} = Membership.invite(scope, member.id)
    member_scope = %{scope | user: member, membership: invitation}
    {:ok, _} = Membership.accept(member_scope, invitation, "Regular Profile")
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

    assert has_element?(view, "nav[aria-label=Admin] a[aria-current=page]", "Privileges")
    assert has_element?(view, "nav[aria-label=Admin] a[href='/test-space/admin']", "Access")
    refute has_element?(view, "#whitelist-email")
    refute has_element?(view, "h2", "Telegram groups")
    assert has_element?(view, "[data-testid='membership']", scope.membership.display_name)
    assert has_element?(view, "[data-testid='membership'] [data-testid='membership-privilege']")
  end

  test "the owner can change privileges and membership lifecycle", %{conn: conn, scope: scope} do
    member = create_user("Managed Member")
    {:ok, invitation} = scope |> Membership.invite(member.id)
    member_scope = %{scope | user: member, membership: invitation}
    {:ok, membership} = member_scope |> Membership.accept(invitation, "Managed Profile")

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
    |> element("[data-testid='reinvite-member'][phx-value-membership_id='#{membership.id}']")
    |> render_click()

    assert {:ok, membership} = scope |> Membership.get(membership.id)
    assert membership.status == :invited
  end
end
