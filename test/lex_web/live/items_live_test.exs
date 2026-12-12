defmodule LexWeb.ItemsLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Items.Item

  setup :authenticate

  test "item detail can be opened directly and edited at the same URL", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)
    item = Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: scope)
    {:ok, view, _html} = live(conn, ~p"/test-space/items/#{item.id}")

    assert has_element?(view, "[data-testid='item-detail']")

    render_click(view, "items:show:edit")
    assert has_element?(view, "[data-testid='item-editor']")
    refute_patched(view)

    view |> element("[data-testid='page-done']") |> render_click()
    assert has_element?(view, "[data-testid='item-detail']")
    refute_patched(view)
  end
end
