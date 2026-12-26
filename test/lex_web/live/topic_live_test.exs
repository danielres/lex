defmodule LexWeb.TopicLiveTest do
  use LexWeb.ConnCase

  import Phoenix.LiveViewTest

  alias Lex.Collaboration
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageRevision

  setup :authenticate

  setup %{current_user: user} do
    scope = create_scope("Test Space", user)

    topic =
      Topic
      |> Ash.Changeset.for_create(:create, %{name: "Summer Plans"}, scope: scope)
      |> Ash.create!()

    %{scope: scope, topic: topic}
  end

  test "returns to the topics index after deleting a topic", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/test-space/topics/summer-plans")

    view |> element("[data-testid='page-delete']") |> render_click()
    assert_redirect(view, ~p"/test-space/topics")
  end

  test "patches both open topic views after a rename", %{conn: conn, scope: scope} do
    {:ok, first, _html} = live(conn, ~p"/test-space/topics/summer-plans")
    second_conn = conn |> recycle() |> log_in_user(scope.user)
    {:ok, second, _html} = live(second_conn, ~p"/test-space/topics/summer-plans")

    first
    |> open_rename()
    |> form("[data-testid='rename-form']", rename: %{name: "Winter Plans"})
    |> render_submit()

    for view <- [first, second] do
      assert_patch(view, ~p"/test-space/topics/winter-plans")
      assert has_element?(view, "h2", "Winter Plans")
      refute has_element?(view, "[data-testid='rename-form']")
    end
  end

  test "keeps editing through a rename and saves when Done is clicked", %{
    conn: conn,
    scope: scope,
    topic: topic
  } do
    {:ok, editor, _html} = live(conn, ~p"/test-space/topics/summer-plans")
    second_conn = conn |> recycle() |> log_in_user(scope.user)
    {:ok, renamer, _html} = live(second_conn, ~p"/test-space/topics/summer-plans")

    editor |> element("[data-testid='editing-toggle']") |> render_click()
    assert {:ok, %Page{} = page} = scope |> Page.description(topic)
    assert {:ok, document} = scope |> Collaboration.open_document("#{page.id}/main")

    renamer
    |> open_rename()
    |> form("[data-testid='rename-form']", rename: %{name: "Winter Plans"})
    |> render_submit()

    assert has_element?(editor, "h2", "Winter Plans")
    assert has_element?(editor, "[data-testid='page-editor'][data-editable='true']")
    refute_patched(editor)

    editor |> element("[data-testid='page-done']") |> render_click()
    assert_push_event(editor, "page_save_requested", %{request_id: request_id})
    refute_patched(editor)

    render_hook(editor, "editing:save", %{
      "request_id" => request_id,
      "documents" => [
        %{
          "document_key" => "main",
          "lexical_state" => %{
            "root" => %{
              "children" => [],
              "text" => "Topic description",
              "type" => "root",
              "version" => 1
            }
          },
          "search_text" => "Topic description"
        }
      ]
    })

    assert_patch(editor, ~p"/test-space/topics/winter-plans")
    assert [%PageRevision{search_text: "Topic description"}] = scope |> PageRevision.list!(page)

    monitor = Process.monitor(document)
    :ok = Collaboration.close_document(document)
    assert_receive {:DOWN, ^monitor, :process, ^document, :normal}
  end

  test "shows empty revision history for a new topic", %{
    conn: conn,
    scope: scope,
    topic: topic
  } do
    {:ok, view, _html} = live(conn, ~p"/test-space/topics/summer-plans/versions")

    assert has_element?(view, "div", "No versions yet")

    view |> element("[data-testid='page-done']") |> render_click()

    assert_patch(view, ~p"/test-space/topics/summer-plans")
    assert {:ok, %Page{} = page} = scope |> Page.description(topic)
    assert [] = scope |> PageRevision.list!(page)
  end

  test "updates a same-slug name in place and closes an unchanged form", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/test-space/topics/summer-plans")

    view
    |> open_rename()
    |> form("[data-testid='rename-form']", rename: %{name: "Summer plans"})
    |> render_submit()

    assert has_element?(view, "h2", "Summer plans")
    refute_patched(view)

    view
    |> open_rename()
    |> form("[data-testid='rename-form']", rename: %{name: "Summer plans"})
    |> render_submit()

    refute has_element?(view, "[data-testid='rename-form']")
    refute_patched(view)
  end

  test "keeps errors in the form and discards them on Escape", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/test-space/topics/summer-plans")

    view
    |> open_rename()
    |> form("[data-testid='rename-form']", rename: %{name: "!!"})
    |> render_submit()

    assert has_element?(
             view,
             "[data-testid='rename-form']",
             "must contain at least one letter or number"
           )

    view
    |> element("[data-testid='rename-form']")
    |> render_keydown(%{"key" => "Escape"})

    refute has_element?(view, "[data-testid='rename-form']")
    assert has_element?(view, "[data-testid='rename-start']")
  end

  defp open_rename(view) do
    view |> element("[data-testid='rename-start']") |> render_click()
    view
  end
end
