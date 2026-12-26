defmodule LexWeb.ItemTypesLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Items
  alias Lex.Items.Schema

  setup :authenticate

  test "owners can toggle a preset without removing it from type management", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)
    {:ok, view, _} = live(conn, ~p"/test-space/items/types")
    toggle = "[data-testid='type-visibility-contact']"
    view |> element(toggle) |> render_click()
    assert {:ok, %{"contact" => false}} = Items.TypeVisibility.by_key(scope)
    view |> element(toggle) |> render_click()
    assert {:ok, %{"contact" => true}} = Items.TypeVisibility.by_key(scope)
  end

  test "a custom type can be edited at its detail URL", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)
    schema = Schema.Presets.fetch("contact") |> Schema.payload() |> Map.put("name", "Client")
    type = Ash.create!(Items.Type, %{schema: schema}, scope: scope)

    {:ok, view, _html} = live(conn, ~p"/test-space/items/types/#{type.id}")
    assert has_element?(view, "[data-testid='item-type-detail']")

    view |> element("[data-testid='item-type-edit']") |> render_click()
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
