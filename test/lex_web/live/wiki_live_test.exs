defmodule LexWeb.WikiLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageDocument
  alias Lex.Wiki.PageLink

  setup :authenticate

  setup %{current_user: current_user} do
    {:ok, scope: create_scope("Test Space", current_user)}
  end

  test "lists links to wiki pages", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")
    scope |> Page.ensure!("Summer Activities")

    {:ok, view, _html} = live(conn, ~p"/test-space/wiki")

    assert has_element?(view, ~s|[data-testid="wiki-page-link"][href="/test-space/wiki/home"]|)

    assert has_element?(
             view,
             ~s|[data-testid="wiki-page-link"][href="/test-space/wiki/summer-activities"]|
           )
  end

  test "the Wiki graph shows endpoints of visible links from Wiki pages", %{
    conn: conn,
    scope: scope
  } do
    home = Page.ensure!(scope, "Home")
    source = Page.ensure!(scope, "Source")
    target = Page.ensure!(scope, "Target")
    isolated = Page.ensure!(scope, "Isolated")
    topic = Ash.create!(Topic, %{name: "Topic"}, scope: scope)
    {:ok, topic_page} = Page.description(scope, topic)
    user = create_user("Member")
    {:ok, invitation} = Membership.invite(scope, user.id)

    {:ok, member} =
      Membership.accept(%{scope | user: user, membership: invitation}, invitation, "Member")

    {:ok, profile} = Page.description(scope, member)
    other_scope = create_scope("Other Space", create_user("Other Owner"))
    other_source = Page.ensure!(other_scope, "Other Source")
    other_target = Page.ensure!(other_scope, "Other Target")

    for {from, to} <- [
          {source, target},
          {source, topic_page},
          {source, profile},
          {topic_page, isolated}
        ] do
      create_page_link(scope, from, to)
    end

    create_page_link(other_scope, other_source, other_target)

    {:ok, view, _html} = live(conn, ~p"/test-space/wiki?view=graph")

    graph = graph_data(view)
    assert graph["home_id"] == home.id

    assert Map.keys(graph["nodes"]) |> Enum.sort() ==
             Enum.sort([home.id, source.id, target.id, topic_page.id, profile.id])

    assert Enum.sort(graph["edges"]) ==
             Enum.sort(for page <- [target, topic_page, profile], do: [source.id, page.id])

    assert {:ok, _} = Membership.disable(scope, member)
    send(view.pid, {:link_graph, :refresh})
    refute Map.has_key?(graph_data(view)["nodes"], profile.id)

    assert has_element?(view, "a[href='/test-space/wiki'][data-phx-link='patch']", "List")
    render_patch(view, ~p"/test-space/wiki")
    refute has_element?(view, "[data-testid='wiki-link-graph']")
    assert has_element?(view, "[data-testid='wiki-page-link']", "Isolated")

    assert has_element?(
             view,
             "a[href='/test-space/wiki?view=graph'][data-phx-link='patch']",
             "Graph"
           )

    render_patch(view, ~p"/test-space/wiki?view=graph")

    render_hook(view, "link_graph:open", %{"id" => isolated.id})
    assert has_element?(view, "[data-testid='wiki-link-graph']")
    render_hook(view, "link_graph:open", %{"id" => topic_page.id})
    assert_redirect(view, ~p"/test-space/topics/topic")
  end

  test "updates a page link after the page is renamed", %{conn: conn, scope: scope} do
    page = scope |> Page.ensure!("Summer Activities")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki")

    Page.rename!(page, "Winter Activities", scope: scope)

    assert has_element?(
             view,
             ~s|[data-testid="wiki-page-link"][href="/test-space/wiki/winter-activities"]|
           )

    refute has_element?(
             view,
             ~s|[data-testid="wiki-page-link"][href="/test-space/wiki/summer-activities"]|
           )
  end

  test "adds a page link after the page is created", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Home")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki")

    scope |> Page.ensure!("Summer Activities")

    assert has_element?(
             view,
             ~s|[data-testid="wiki-page-link"][href="/test-space/wiki/summer-activities"]|
           )
  end

  test "sorts pages by a column and toggles its direction", %{conn: conn, scope: scope} do
    scope |> Page.ensure!("Winter Activities")
    scope |> Page.ensure!("Summer Activities")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki")

    assert has_element?(
             view,
             "th[aria-sort=descending] button[phx-value-sort-by=last_updated_at]"
           )

    view
    |> element("button[phx-value-sort-by=name]")
    |> render_click()

    assert has_element?(view, "th[aria-sort=ascending] button[phx-value-sort-by=name]")
    assert has_element?(view, "tbody tr:first-child", "Summer Activities")

    view
    |> element("button[phx-value-sort-by=name]")
    |> render_click()

    assert has_element?(view, "th[aria-sort=descending] button[phx-value-sort-by=name]")
    assert has_element?(view, "tbody tr:first-child", "Winter Activities")
  end

  test "keeps the selected sort when pages change", %{conn: conn, scope: scope} do
    page = scope |> Page.ensure!("Summer Activities")
    scope |> Page.ensure!("Winter Activities")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki")

    view
    |> element("button[phx-value-sort-by=name]")
    |> render_click()

    Page.rename!(page, "Autumn Activities", scope: scope)

    assert has_element?(view, "th[aria-sort=ascending] button[phx-value-sort-by=name]")
    assert has_element?(view, "tbody tr:first-child", "Autumn Activities")
  end

  test "sorts and refreshes pages by their latest persisted document", %{
    conn: conn,
    scope: scope
  } do
    first_page = scope |> Page.ensure!("First Page")
    scope |> Page.ensure!("Second Page")
    {:ok, view, _html} = live(conn, ~p"/test-space/wiki")

    assert :ok = first_page |> PageDocument.persist_collaboration("main", document("updated"))

    assert has_element?(view, "tbody tr:first-child", "First Page")
  end

  defp create_page_link(scope, source, target) do
    Ash.create!(PageLink, %{source_page_id: source.id, target_page_id: target.id},
      scope: scope,
      authorize?: false
    )
  end

  defp graph_data(view) do
    [{_tag, attrs, _children}] =
      view
      |> render()
      |> LazyHTML.from_fragment()
      |> LazyHTML.query("#wiki-link-graph")
      |> LazyHTML.to_tree()

    {"data-graph", json} = List.keyfind(attrs, "data-graph", 0)
    Jason.decode!(json)
  end

  defp document(text) do
    doc = Yex.Doc.new()
    doc |> Yex.Doc.get_text("content") |> Yex.Text.insert(0, text)
    doc
  end
end
