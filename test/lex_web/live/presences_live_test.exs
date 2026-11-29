defmodule LexWeb.PresencesLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.Membership
  alias Lex.Accounts.Presence

  setup :authenticate

  setup %{current_user: current_user} do
    {:ok, scope: create_scope("Test Space", current_user)}
  end

  test "excludes the authenticated user from the presence list", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/test-space")

    refute has_element?(view, "[data-testid=presence]")
  end

  test "renders as a sticky child LiveView", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/test-space")

    assert [_presence_view] = live_children(view)
    assert has_element?(view, "[data-testid=presences-live][data-phx-sticky]")
  end

  test "lists current-space memberships once with profile links", %{conn: conn, scope: scope} do
    member = create_user("Account Name")
    {:ok, membership} = Membership.invite(scope, member.id)
    member_scope = %{scope | user: member, membership: membership}
    {:ok, membership} = Membership.accept(member_scope, membership, "Space Name")
    create_scope("Other Space", member)

    for path <- ["/test-space", "/test-space", "/other-space"] do
      member_conn = conn |> recycle() |> log_in_user(member)
      {:ok, _member_view, _html} = live(member_conn, path)
    end

    {:ok, view, _html} = live(conn, "/test-space")

    assert has_element?(
             view,
             "[data-testid=presence-profile][href='/test-space/members/#{membership.slug}']",
             "Space Name"
           )

    profiles =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("[data-testid=presence-profile]")
      |> LazyHTML.to_tree()

    assert [_profile] = profiles
  end

  test "tracks other rooms only while the viewer has access", %{conn: conn, scope: scope} do
    online = create_user("Online Member")
    allowed = create_scope("Allowed Space", online)
    pending = create_scope("Pending Space", online)
    private = create_scope("Private Space", online)

    for other_scope <- [allowed, pending, private] do
      :ok =
        Group.join(
          :lex,
          "presences/space/#{other_scope.space.id}",
          Presence.from_scope(other_scope)
        )
    end

    activate_membership(allowed, scope.user)
    {:ok, invitation} = Membership.invite(pending, scope.user.id)
    invited = %{pending | user: scope.user, membership: invitation}

    {:ok, view, _html} = live(conn, ~p"/test-space")
    assert has_element?(view, "[data-testid=other-space-presence][href='/allowed-space']")

    assert has_element?(
             view,
             "button[popovertarget='navbar-presences-dropdown']",
             "1 person online in other spaces"
           )

    refute has_element?(view, "[data-testid=other-space-presence][href='/pending-space']")
    refute has_element?(view, "[data-testid=other-space-presence][href='/private-space']")
    refute has_element?(view, "[data-testid=presence-profile]")

    {:ok, active} = Membership.accept(invited, invitation, "Viewer")

    assert_eventually(fn ->
      has_element?(view, "[data-testid=other-space-presence][href='/pending-space']")
    end)

    assert has_element?(
             view,
             "button[popovertarget='navbar-presences-dropdown']",
             "1 person online in other spaces"
           )

    {:ok, _disabled} = Membership.disable(pending, active)

    assert_eventually(fn ->
      !has_element?(view, "[data-testid=other-space-presence][href='/pending-space']")
    end)

    :ok = Group.leave(:lex, "presences/space/#{allowed.space.id}")
    assert_eventually(fn -> !has_element?(view, "[data-testid=other-space-presence]") end)
  end

  test "the navbar drawer toggle opens the drawer", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/test-space")

    assert has_element?(view, "[data-testid=drawer][data-drawer-open=false]")

    view
    |> element("[data-testid=drawer-toggle]")
    |> render_click()

    assert_push_event(view, "local-settings-changed", %{drawer: %{open: true}})
    assert has_element?(view, "[data-testid=drawer][data-drawer-open=true]")
  end

  test "initializes the drawer from local settings", %{conn: conn} do
    conn =
      put_connect_params(conn, %{
        "local_settings" => %{"drawer" => %{"open" => true}}
      })

    {:ok, view, _html} = live(conn, ~p"/test-space")

    assert has_element?(view, "[data-testid=drawer][data-drawer-open=true]")
  end

  test "ignores an invalid stored drawer state", %{conn: conn} do
    conn =
      put_connect_params(conn, %{
        "local_settings" => %{"drawer" => %{"open" => "true"}}
      })

    {:ok, view, _html} = live(conn, ~p"/test-space")

    assert has_element?(view, "[data-testid=drawer][data-drawer-open=false]")
  end

  defp activate_membership(space_scope, user) do
    {:ok, membership} = Membership.invite(space_scope, user.id)
    member_scope = %{space_scope | user: user, membership: membership}
    {:ok, _membership} = Membership.accept(member_scope, membership, "Viewer")
  end

  defp assert_eventually(condition, attempts \\ 20)

  defp assert_eventually(condition, attempts) when attempts > 0 do
    unless condition.() do
      Process.sleep(25)
      assert_eventually(condition, attempts - 1)
    end
  end

  defp assert_eventually(_condition, 0), do: flunk("condition did not become true")
end
