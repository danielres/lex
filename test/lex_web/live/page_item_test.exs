defmodule LexWeb.PageItemTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Items
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageDocument
  alias Lex.Wiki.PageRevision

  setup :authenticate

  setup %{current_user: user} do
    scope = create_scope("Test Space", user)
    page = Page.ensure!(scope, "Home")
    {:ok, item} = Items.create("contact", %{"title" => "Alice"}, scope)
    {:ok, scope: scope, page: page, item: item}
  end

  test "revisions keep the reference and opening the item reads fresh details", %{
    conn: conn,
    scope: scope,
    page: page,
    item: item
  } do
    embed = %{"type" => "item-embed", "itemId" => item.id, "version" => 1, "format" => ""}
    state = %{"root" => %{"type" => "root", "version" => 1, "children" => [embed]}}
    content = %{lexical_state: state, search_text: ""}
    assert :ok = Lex.DataCase.save_page_revision(scope, page, content, nil)

    {:ok, view, _} = live(conn, ~p"/test-space/wiki/home/versions")
    render_hook(view, "items:preview", %{"id" => item.id})
    assert_reply(view, %{html: html})
    assert html =~ "Alice"

    Ash.update!(item, %{title: "Bob"}, scope: scope)
    render_hook(view, "items:show", %{"id" => item.id})
    assert has_element?(view, "[data-testid='item-detail']")
    assert render(view) =~ "Bob"
    render_hook(view, "items:close", %{})
    refute has_element?(view, "[data-testid='item-detail']")

    assert {:ok, %{lexical_state: ^state}} = PageDocument.get_content(scope, page, "main")
    assert [%{lexical_state: ^state}] = PageRevision.list!(scope, page)
  end

  test "deleted and cross-space references disclose no item data", %{
    conn: conn,
    scope: scope,
    item: item
  } do
    other = create_scope("Other Space", scope.user)
    {:ok, foreign} = Items.create("contact", %{"title" => "Private contact"}, other)
    Ash.destroy!(item, scope: scope)
    {:ok, view, _} = live(conn, ~p"/test-space/wiki/home")

    for id <- [foreign.id, item.id] do
      render_hook(view, "items:preview", %{"id" => id})
      assert_reply(view, %{html: nil})
      render_hook(view, "items:show", %{"id" => id})
      refute has_element?(view, "[data-testid='item-detail']")
    end
  end
end
