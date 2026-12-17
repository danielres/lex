defmodule LexWeb.ItemsLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Items.Item
  alias Lex.Topics.Tagging

  setup :authenticate

  test "item detail can be opened directly and edited at the same URL", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)
    item = Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: scope)
    {:ok, view, _html} = live(conn, ~p"/test-space/items/#{item.id}")

    assert has_element?(view, "[data-testid='item-detail']")

    view |> element("[data-testid='item-edit']") |> render_click()
    assert has_element?(view, "[data-testid='item-editor']")
    refute_patched(view)

    view |> element("[data-testid='page-done']") |> render_click()
    assert has_element?(view, "[data-testid='item-detail']")
    refute_patched(view)
  end

  test "removing a tagging is revealed only when editing it", %{conn: conn, current_user: user} do
    scope = create_scope("Test Space", user)
    item = Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: scope)
    topic = Ash.create!(Lex.Topics.Topic, %{name: "Cycling"}, scope: scope)
    assert {:ok, _tagging} = Tagging.Item.set(item, topic.id, 5, scope)

    {:ok, view, _html} = live(conn, ~p"/test-space/items/#{item.id}")
    refute has_element?(view, "[data-testid='item-taggings']")

    view |> element("[data-testid='item-taggings-toggle']") |> render_click()
    assert has_element?(view, "[data-testid='item-taggings']")
    refute has_element?(view, "[data-testid='item-tagging-remove']")

    view |> element("[data-testid='item-tagging-edit']") |> render_click()
    assert has_element?(view, "[data-testid='item-tagging-remove']")
  end
end
