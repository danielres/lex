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

  test "type changes and field removals only take effect on save", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)

    attrs = %{
      preset_key: "video",
      title: "Video",
      fields: %{"url" => "https://youtu.be/eQxrcCr6UAc"}
    }

    item = Ash.create!(Item, attrs, scope: scope)
    {:ok, view, _html} = live(conn, ~p"/test-space/items/#{item.id}")

    for action <- [:cancel, :save] do
      view |> element("[data-testid='item-edit']") |> render_click()
      view |> element("[data-testid='item-change-type']") |> render_click()

      view
      |> form("[data-testid='item-type-selector']", item: %{type_id: "contact"})
      |> render_change()

      assert has_element?(view, "[data-testid='item-other-fields']")
      view |> element("[data-testid='item-remove-field']") |> render_click()
      refute has_element?(view, "[data-testid='item-other-fields']")

      case action do
        :cancel ->
          view |> element("[data-testid='page-done']") |> render_click()
          assert Ash.get!(Item, item.id, scope: scope).preset_key == "video"

        :save ->
          view |> form("[data-testid='item-form']") |> render_submit()
          saved = Ash.get!(Item, item.id, scope: scope)
          assert saved.preset_key == "contact"
          refute Map.has_key?(saved.fields, "url")
      end
    end
  end

  test "conversion saves edits made before switching types", %{conn: conn, current_user: user} do
    scope = create_scope("Test Space", user)

    attrs = %{
      preset_key: "video",
      title: "Video",
      fields: %{"url" => "https://example.org", "channel" => "Old"}
    }

    item = Ash.create!(Item, attrs, scope: scope)
    {:ok, view, _html} = live(conn, ~p"/test-space/items/#{item.id}")

    view |> element("[data-testid='item-edit']") |> render_click()

    view
    |> form("[data-testid='item-form']", item: %{fields: %{channel: "New"}})
    |> render_change()

    view |> element("[data-testid='item-change-type']") |> render_click()

    view
    |> form("[data-testid='item-type-selector']", item: %{type_id: "contact"})
    |> render_change()

    view |> form("[data-testid='item-form']") |> render_submit()

    saved = Ash.get!(Item, item.id, scope: scope)
    assert saved.preset_key == "contact"
    assert saved.fields["channel"] == "New"
  end

  test "an empty topic panel opens the add form directly and collapses on cancel", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)
    item = Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: scope)
    {:ok, view, _html} = live(conn, ~p"/test-space/items/#{item.id}")
    toggle = element(view, "[data-testid='item-taggings-toggle']")

    render_click(toggle)
    assert has_element?(view, "[data-testid='item-tagging-form']")
    view |> element("[data-testid='item-tagging-cancel']") |> render_click()
    refute has_element?(view, "[data-testid='item-tagging-form']")

    render_click(toggle)
    assert has_element?(view, "[data-testid='item-tagging-form']")
    render_click(toggle)
    refute has_element?(view, "[data-testid='item-tagging-form']")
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
