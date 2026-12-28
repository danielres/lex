defmodule LexWeb.MembersLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.Membership

  setup :authenticate

  setup %{current_user: current_user} do
    {:ok, scope: create_scope("Test Space", current_user)}
  end

  test "active members can view the member directory", %{conn: conn, scope: scope} do
    member = create_user("Directory Member")
    member_scope = scope |> add_member(member, "Member Profile")
    invited_user = create_user("Invited Person")
    {:ok, _membership} = scope |> Membership.invite(invited_user.id)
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

  test "invited members are redirected to onboarding", %{conn: conn, scope: scope} do
    user = create_user("Invited Member")
    {:ok, _membership} = scope |> Membership.invite(user.id)
    conn = conn |> recycle() |> log_in_user(user)

    assert {:error, {:redirect, %{to: "/test-space/join"}}} =
             live(conn, ~p"/test-space/members")
  end

  defp add_member(scope, user, display_name) do
    {:ok, membership} = scope |> Membership.invite(user.id)
    member_scope = %{scope | membership: membership, user: user}
    {:ok, membership} = member_scope |> Membership.accept(membership, display_name)

    %{member_scope | membership: membership}
  end
end
