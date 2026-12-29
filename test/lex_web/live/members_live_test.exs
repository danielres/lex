defmodule LexWeb.MembersLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.Membership

  setup :authenticate

  setup %{current_user: current_user} do
    {:ok, scope: create_scope("Test Space", current_user)}
  end

  test "active members can view the member directory", %{conn: conn, scope: scope} do
    enable_google_auth()
    member = create_user("Directory Member")
    member_scope = scope |> add_member(member, "Member Profile")
    invited_user = create_user("Invited Person")
    scope |> grant_access(invited_user)
    conn = conn |> recycle() |> log_in_user(member)

    {:ok, view, _html} = live(conn, ~p"/test-space/members")

    assert has_element?(view, "[data-testid='membership']", "Member Profile")
    refute has_element?(view, "[data-testid='membership']", "Directory Member")
    assert has_element?(view, "[data-testid='membership']", scope.membership.display_name)
    refute has_element?(view, "[data-testid='membership']", "Invited Person")
    refute has_element?(view, "[data-testid='membership-privilege']")
    refute has_element?(view, "[data-testid='disable-member']")
    refute has_element?(view, "[data-testid='manage-access-button']")
    assert member_scope.membership.status == :active
  end

  test "without Google the owner sees the directory without whitelist controls", %{conn: conn} do
    set_test_env("GOOGLE_CLIENT_SECRET", "  ")
    {:ok, view, _} = live(conn, ~p"/test-space/members")
    assert has_element?(view, "[data-testid=memberships]")
    refute has_element?(view, "[data-testid=manage-access-button]")
  end

  test "the open directory follows joins, disables and re-enables", %{conn: conn, scope: scope} do
    enable_google_auth()
    {:ok, view, _} = live(conn, ~p"/test-space/members")
    view |> element("[data-testid=manage-access-button]") |> render_click()

    guest = add_member(scope, create_user("Guest"), "New member")
    assert has_element?(view, "[data-testid=membership]", "New member")

    {:ok, disabled} = Membership.disable(scope, guest.membership)
    refute has_element?(view, "[data-testid=membership]", "New member")

    {:ok, _} = Membership.enable(scope, disabled)
    assert has_element?(view, "[data-testid=membership]", "New member")
  end

  test "invited members are redirected to onboarding", %{conn: conn, scope: scope} do
    user = create_user("Invited Member")
    scope |> grant_access(user)
    conn = conn |> recycle() |> log_in_user(user)

    assert {:error, {:redirect, %{to: "/test-space/join"}}} =
             live(conn, ~p"/test-space/members")
  end

  test "losing member management hides an open whitelist", %{conn: conn, scope: scope} do
    enable_google_auth()
    user = create_user("Manager")
    manager = add_member(scope, user, "Manager")
    {:ok, membership} = Membership.set_privileges(scope, manager.membership, [:manage_members])
    :ok = Lex.Access.WhitelistedEmails.add(scope, "private@example.org")
    conn = conn |> recycle() |> log_in_user(user)
    {:ok, view, _} = live(conn, ~p"/test-space/members")
    view |> element("[data-testid=manage-access-button]") |> render_click()
    assert has_element?(view, "[data-testid=whitelisted-email]")
    {:ok, _} = Membership.set_privileges(scope, membership, [])
    refute has_element?(view, "[data-testid=whitelisted-email]")
    refute has_element?(view, "[data-testid=manage-access-button]")
  end

  defp add_member(scope, user, display_name) do
    member_scope = scope |> grant_access(user)
    {:ok, membership} = member_scope |> Membership.join(display_name)

    %{member_scope | membership: membership}
  end
end
