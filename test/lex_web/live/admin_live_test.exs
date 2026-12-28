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
    view |> element("[data-testid=manage-access-button]") |> render_click()
    assert has_element?(view, "h2", "Whitelisted email addresses")
    assert has_element?(view, "#add-whitelisted-email", "Add")

    view
    |> form("#whitelist-email", whitelisted_email: %{email: "guest@example.org"})
    |> render_submit()

    assert has_element?(view, "[id^=whitelisted-email-] span", "guest@example.org")
    view |> element("button[id^=remove-email-]", "Remove") |> render_click()
    refute has_element?(view, "[id^=whitelisted-email-] span", "guest@example.org")
  end

  test "renders the owner and privilege controls", %{
    conn: conn,
    scope: scope
  } do
    {:ok, view, _html} = live(conn, ~p"/test-space/admin")

    assert has_element?(view, "[data-testid='membership']", scope.membership.display_name)
    assert has_element?(view, "[data-testid='membership'] [data-testid='membership-privilege']")
  end

  test "the owner can change privileges and membership lifecycle", %{conn: conn, scope: scope} do
    member = create_user("Managed Member")
    {:ok, invitation} = scope |> Membership.invite(member.id)
    member_scope = %{scope | user: member, membership: invitation}
    {:ok, membership} = member_scope |> Membership.accept(invitation, "Managed Profile")

    {:ok, view, _html} = live(conn, ~p"/test-space/admin")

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
