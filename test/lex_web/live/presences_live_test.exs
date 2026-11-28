defmodule LexWeb.PresencesLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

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
end
