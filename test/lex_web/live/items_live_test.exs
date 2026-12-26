defmodule LexWeb.ItemsLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Items.Item
  alias Lex.Topics.Tagging

  setup :authenticate

  test "type filters switch and clear through URL patches", %{conn: conn, current_user: user} do
    scope = create_scope("Test Space", user)
    Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: scope)

    schema =
      Lex.Items.Schema.Presets.fetch("contact")
      |> Lex.Items.Schema.payload()
      |> Map.put("name", "Family Doctor")

    type = Ash.create!(Lex.Items.Type, %{schema: schema}, scope: scope)
    Ash.create!(Item, %{item_type_id: type.id, title: "Bob"}, scope: scope)
    {:ok, view, _} = live(conn, ~p"/test-space/items?filter=family-doctor")
    preview = "[data-testid='item-preview']"
    filter = "[data-testid='item-filter']"
    assert has_element?(view, preview, "Bob")
    refute has_element?(view, preview, "Alice")
    view |> element(preview, "Bob") |> render_click()
    view |> element("[data-testid='items-return']") |> render_click()
    assert_patch(view, ~p"/test-space/items?filter=family-doctor")
    refute has_element?(view, preview, "Alice")
    view |> element(filter, "Contact") |> render_click()
    assert_patch(view, ~p"/test-space/items?filter=contact")
    assert has_element?(view, preview, "Alice")
    refute has_element?(view, preview, "Bob")
    view |> element(filter, "Contact") |> render_click()
    assert_patch(view, ~p"/test-space/items")
    assert has_element?(view, preview, "Bob")
  end

  test "renaming the active type updates its filter URL", %{conn: conn, current_user: user} do
    scope = create_scope("Test Space", user)

    schema =
      Lex.Items.Schema.Presets.fetch("contact")
      |> Lex.Items.Schema.payload()
      |> Map.put("name", "Client")

    type = Ash.create!(Lex.Items.Type, %{schema: schema}, scope: scope)
    {:ok, _} = Lex.Items.create(type.id, %{"title" => "Alice"}, scope)
    {:ok, view, _} = live(conn, ~p"/test-space/items?filter=client")
    Ash.update!(type, %{schema: Map.put(schema, "name", "Customer")}, scope: scope)
    assert_patch(view, ~p"/test-space/items?filter=customer")
    assert has_element?(view, "[data-testid='item-preview']", "Alice")
  end

  test "live changes update counts and clear the last active filter", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)
    {:ok, first} = Lex.Items.create("contact", %{"title" => "Alice"}, scope)
    {:ok, view, _} = live(conn, ~p"/test-space/items?filter=contact")
    {:ok, second} = Lex.Items.create("contact", %{"title" => "Bob"}, scope)
    filter = "[data-testid='item-filter']"
    assert has_element?(view, filter, ~r/Contact\s*2/)
    assert has_element?(view, "[data-testid='item-preview']", "Bob")

    Ash.update!(first, %{type_key: "video", fields: %{"url" => "https://youtu.be/eQxrcCr6UAc"}},
      scope: scope
    )

    assert has_element?(view, filter, ~r/Video\s*1/)
    refute has_element?(view, "[data-testid='item-preview']", "Alice")
    Ash.destroy!(second, scope: scope)
    assert_patch(view, ~p"/test-space/items")
    assert has_element?(view, "[data-testid='item-preview']", "Alice")
    refute has_element?(view, filter, "Contact")
  end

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
    toggle = element(view, "[data-testid='relevancy-toggle']")

    render_click(toggle)
    assert has_element?(view, "[data-testid='relevancy-form']")
    view |> element("[data-testid='relevancy-cancel']") |> render_click()
    refute has_element?(view, "[data-testid='relevancy-form']")

    render_click(toggle)
    assert has_element?(view, "[data-testid='relevancy-form']")
    render_click(toggle)
    refute has_element?(view, "[data-testid='relevancy-form']")
  end

  test "selecting another member's rated topic starts my own rating", %{
    conn: conn,
    current_user: user
  } do
    scope = create_scope("Test Space", user)
    item = Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: scope)
    topic = Ash.create!(Lex.Topics.Topic, %{name: "Cycling"}, scope: scope)
    member = create_user("Member")
    {:ok, invitation} = Lex.Accounts.Membership.invite(scope, member.id)
    other = %{scope | user: member, membership: invitation}
    {:ok, membership} = Lex.Accounts.Membership.accept(other, invitation, member.display_name)
    assert {:ok, _} = Tagging.Relevancy.set(item, topic.id, 8, %{other | membership: membership})

    {:ok, view, _html} = live(conn, ~p"/test-space/items/#{item.id}")
    view |> element("[data-testid='relevancy-toggle']") |> render_click()
    view |> element("[data-testid='relevancy-rate']") |> render_click()

    assert has_element?(
             view,
             "[data-testid='relevancy-topic-body-#{topic.id}'] [data-testid='relevancy-form']"
           )

    refute has_element?(view, "[data-testid='relevancy-remove']")
    view |> form("[data-testid='relevancy-form']") |> render_submit()

    assert {:ok, %{groups: [%{average_relevancy: 4.5}]}} = Tagging.Relevancy.list(item, scope)
  end

  test "only the general add form shows a topic picker", %{conn: conn, current_user: user} do
    scope = create_scope("Test Space", user)
    item = Ash.create!(Item, %{preset_key: "contact", title: "Alice"}, scope: scope)
    topic = Ash.create!(Lex.Topics.Topic, %{name: "Cycling"}, scope: scope)
    assert {:ok, _tagging} = Tagging.Relevancy.set(item, topic.id, 5, scope)

    {:ok, view, _html} = live(conn, ~p"/test-space/items/#{item.id}")
    refute has_element?(view, "[data-testid='relevancy-expanded']")

    view |> element("[data-testid='relevancy-toggle']") |> render_click()
    assert has_element?(view, "[data-testid='relevancy-expanded']")
    refute has_element?(view, "[data-testid='relevancy-remove']")

    view |> element("[data-testid='relevancy-rate']") |> render_click()

    assert has_element?(
             view,
             "[data-testid='relevancy-topic-body-#{topic.id}'] [data-testid='relevancy-remove']"
           )

    refute has_element?(view, "[data-testid='relevancy-picker']")

    view |> element("[data-testid='relevancy-cancel']") |> render_click()
    view |> element("[data-testid='relevancy-add']") |> render_click()
    assert has_element?(view, "[data-testid='relevancy-picker']")
  end
end
