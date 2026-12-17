defmodule LexWeb.ItemTypesLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Items.{ItemType, Schema}
  alias Lex.Items.Schema.Presets

  setup :authenticate

  test "a custom type can be edited at its detail URL", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)
    schema = Presets.fetch("contact") |> Schema.payload()
    type = Ash.create!(ItemType, %{schema: schema}, scope: scope)

    {:ok, view, _html} = live(conn, ~p"/test-space/items/types/#{type.id}")
    assert has_element?(view, "[data-testid='item-type-detail']")

    render_click(view, "edit-type")
    assert has_element?(view, "[data-testid='item-type-editor']")
    refute_patched(view)

    view |> element("[data-testid='page-done']") |> render_click()
    assert has_element?(view, "[data-testid='item-type-detail']")
    refute_patched(view)

    result = view |> element("[data-testid='back-to-item-types']") |> render_click()
    assert {:ok, index_view, _html} = follow_redirect(result, conn, ~p"/test-space/items/types")
    assert has_element?(index_view, "[data-testid='item-types']")
  end
end
