defmodule LexWeb.FormerMemberLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.FormerMember
  alias Lex.Accounts.Membership
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic

  setup :authenticate

  test "only the owner can inspect a former member's retained profile", %{
    conn: conn,
    current_user: owner
  } do
    scope = create_scope("Test Space", owner)
    former_scope = add_member(scope, "Private Account Name", "Former Display Name")
    viewer_scope = add_member(scope, "Viewer", "Viewer")
    topic = Ash.create!(Topic, %{name: "Mentoring"}, action: :create, scope: scope)

    {:ok, _tagging} =
      Tagging.set(
        former_scope.membership,
        topic,
        viewer_scope.membership,
        %{dimensions: %{}, text: "A retained endorsement"},
        scope: viewer_scope
      )

    {:ok, _viewer} = Membership.set_privileges(scope, viewer_scope.membership, [:manage_members])
    {:ok, former} = Membership.disable(scope, former_scope.membership)
    path = ~p"/test-space/members/former/1"
    profile_selector = "[data-testid='former-member-profile']"

    {:ok, owner_view, owner_html} = live(conn, path)
    assert has_element?(owner_view, profile_selector, "Former Display Name")
    assert has_element?(owner_view, profile_selector, "A retained endorsement")
    refute owner_html =~ "Private Account Name"

    viewer_conn = conn |> recycle() |> log_in_user(viewer_scope.user)
    {:ok, viewer_view, viewer_html} = live(viewer_conn, path)

    assert {:ok, %{slug: %Ash.ForbiddenField{}}} =
             Ash.get(FormerMember, former.id, scope: viewer_scope)

    assert has_element?(viewer_view, "[data-testid='former-member']")
    refute has_element?(viewer_view, profile_selector)
    refute viewer_html =~ "Former Display Name"
    refute viewer_html =~ "A retained endorsement"

    {:ok, reinvited} = Membership.reinvite(scope, former)
    assert {:ok, %{id: id}} = FormerMember.find_by_number(scope, 1)
    assert id == former.id
    {:ok, active} = Membership.accept(former_scope, reinvited, nil)
    assert active.slug == former.slug

    {:ok, expired_view, expired_html} = live(viewer_conn, path)
    refute has_element?(expired_view, "[data-testid='former-member']")
    refute expired_html =~ "Former Display Name"

    {:ok, disabled_again} = Membership.disable(scope, active)
    assert {:ok, %{id: id}} = FormerMember.find_by_number(scope, 1)
    assert id == disabled_again.id
  end

  test "former profile numbers follow membership order, even when disabled in reverse", %{
    current_user: owner
  } do
    scope = create_scope("Test Space", owner)
    first = add_member(scope, "First", "First")
    second = add_member(scope, "Second", "Second")
    {:ok, _} = Membership.disable(scope, second.membership)
    {:ok, disabled_first} = Membership.disable(scope, first.membership)
    first_id = first.membership.id
    second_id = second.membership.id

    assert {:ok, %{id: ^first_id}} = FormerMember.find_by_number(scope, 1)
    assert {:ok, %{id: ^second_id}} = FormerMember.find_by_number(scope, 2)

    {:ok, reinvited} = Membership.reinvite(scope, disabled_first)
    {:ok, _} = Membership.accept(first, reinvited, nil)

    assert {:ok, %{id: ^second_id}} = FormerMember.find_by_number(scope, 1)
    assert {:ok, nil} = FormerMember.find_by_number(scope, 2)
  end

  defp add_member(scope, account_name, display_name) do
    user = create_user(account_name)
    {:ok, invitation} = Membership.invite(scope, user.id)
    member_scope = %{scope | user: user, membership: invitation}
    {:ok, membership} = Membership.accept(member_scope, invitation, display_name)
    %{member_scope | membership: membership}
  end
end
