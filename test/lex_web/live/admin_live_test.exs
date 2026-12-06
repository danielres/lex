defmodule LexWeb.AdminLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.Membership
  alias Lex.Accounts.Privilege
  alias Lex.Wiki.Page

  setup :authenticate

  setup %{current_user: current_user} do
    {:ok, scope: create_scope("Test Space", current_user)}
  end

  test "the owner can invite an existing user", %{conn: conn, scope: scope} do
    user = create_user("New Member")

    {:ok, view, _html} = live(conn, ~p"/test-space/admin")

    view
    |> element("[data-testid='add-members-button']")
    |> render_click()

    view
    |> element("[data-testid='invite-member'][phx-value-user_id='#{user.id}']")
    |> render_click()

    assert has_element?(view, "[data-testid='membership']", "New Member")
    refute has_element?(view, "[data-testid='invite-member'][phx-value-user_id='#{user.id}']")

    invited_scope = %{scope | membership: nil, user: user}
    assert {:ok, membership} = invited_scope |> Membership.get()
    assert membership.status == :invited
  end

  test "the owner sees all effective privileges as selected and read-only", %{
    conn: conn,
    scope: scope
  } do
    {:ok, view, _html} = live(conn, ~p"/test-space/admin")
    owner_row = "#memberships-list-#{scope.membership.id}"

    for privilege <- Privilege.values() do
      selector =
        ~s(#{owner_row} [data-testid="membership-privilege"][phx-value-privilege="#{privilege}"][aria-pressed="true"][inert])

      assert has_element?(view, selector)
    end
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
