defmodule Lex.Wiki.PageDocumentTest do
  use Lex.DataCase

  alias Lex.Accounts.Membership
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageDocument

  setup do
    {:ok, scope: create_scope()}
  end

  test "persists and restores a document", %{scope: scope} do
    page = scope |> Page.ensure!("home")

    assert :ok = page |> PageDocument.persist_collaboration("main", document("first version"))
    assert scope |> restored_text(page, "main") == "first version"
    [first_document] = Ash.read!(PageDocument, scope: scope)

    assert :ok = page |> PageDocument.persist_collaboration("main", document("second version"))
    assert scope |> restored_text(page, "main") == "second version"
    [second_document] = Ash.read!(PageDocument, scope: scope)

    assert DateTime.after?(second_document.updated_at, first_document.updated_at)
  end

  test "saves page content with its searchable text and content hash", %{scope: scope} do
    page = scope |> Page.ensure!("Home")
    lexical_state = lexical_state("First version", format: 0)

    assert :ok =
             scope
             |> Lex.DataCase.save_page_document(
               page,
               "main",
               document("first version"),
               %{lexical_state: lexical_state, search_text: "First version"}
             )

    [page_document] = Ash.read!(PageDocument, scope: scope)

    assert page_document.lexical_state == lexical_state
    assert page_document.search_text == "First version"
    assert String.length(page_document.content_hash) == 64

    assert {:ok, content} = scope |> PageDocument.get_content(page, "main")
    assert content.lexical_state == lexical_state
    assert content.content_hash == page_document.content_hash
  end

  test "persists empty nested document content", %{scope: scope} do
    page = scope |> Page.ensure!("Home")
    lexical_state = lexical_state("", format: 0)

    assert :ok =
             scope
             |> Lex.DataCase.save_page_document(
               page,
               "caption-1",
               document(""),
               %{lexical_state: lexical_state, search_text: ""}
             )

    page_document =
      Enum.find(Ash.read!(PageDocument, scope: scope), &(&1.document_key == "caption-1"))

    assert page_document.lexical_state == lexical_state
    assert page_document.search_text == ""
  end

  test "persists a non-text document with empty searchable text", %{scope: scope} do
    page = scope |> Page.ensure!("Home")

    lexical_state = %{
      "root" => %{
        "children" => [%{"type" => "horizontalrule", "version" => 1}],
        "type" => "root",
        "version" => 1
      }
    }

    assert :ok =
             scope
             |> Lex.DataCase.save_page_document(
               page,
               "main",
               document(""),
               %{lexical_state: lexical_state, search_text: ""}
             )

    [page_document] = Ash.read!(PageDocument, scope: scope)
    assert page_document.search_text == ""
  end

  test "rolls back earlier documents when a later document is invalid", %{scope: scope} do
    page = scope |> Page.ensure!("Home")
    {:ok, yjs_state} = document("Text") |> Yex.encode_state_as_update()

    main = %{
      document_key: "main",
      lexical_state: lexical_state("Text", format: 0),
      search_text: "Text",
      yjs_state: yjs_state
    }

    invalid = %{main | document_key: ""}
    metadata = %{contributor_membership_ids: [], restored_from_revision_id: nil}

    assert {:error, _error} = scope |> Page.save(page, [main, invalid], metadata)
    assert {:ok, nil} = scope |> PageDocument.get_content(page, "main")
    assert [] = scope |> Lex.Wiki.PageRevision.list!(page)
  end

  test "checks the current privileges when saving with a stale editor scope", %{scope: owner} do
    page = owner |> Page.ensure!("Home")
    user = create_user("Editor")
    {:ok, invited} = owner |> Membership.invite(user.id)
    editor = %{owner | user: user, membership: invited}
    {:ok, membership} = editor |> Membership.accept(invited, "Editor")
    {:ok, membership} = owner |> Membership.set_privileges(membership, [:author_shared_content])
    editor = %{editor | membership: membership}
    assert {:ok, _membership} = owner |> Membership.set_privileges(membership, [])

    content = %{lexical_state: lexical_state("Edit", format: 0), search_text: "Edit"}

    assert {:error, _error} =
             Lex.DataCase.save_page_document(editor, page, "main", document("Edit"), content)

    assert {:ok, nil} = owner |> PageDocument.get_content(page, "main")
  end

  test "rejects a page from another space", %{scope: scope} do
    page = scope |> Page.ensure!("Home")
    other_scope = create_scope("Other Space", create_user("Other Owner"))
    content = %{lexical_state: lexical_state("Edit", format: 0), search_text: "Edit"}

    assert {:error, _error} =
             Lex.DataCase.save_page_document(other_scope, page, "main", document("Edit"), content)

    assert {:ok, nil} = scope |> PageDocument.get_content(page, "main")
  end

  test "denies direct document writes", %{scope: scope} do
    page = scope |> Page.ensure!("Home")

    result =
      PageDocument
      |> Ash.Changeset.for_create(
        :save,
        %{
          content_hash: String.duplicate("0", 64),
          document_key: "main",
          lexical_state: lexical_state("Text", format: 0),
          page_id: page.id,
          search_text: "Text",
          yjs_state: <<0>>
        },
        scope: scope
      )
      |> Ash.create()

    assert {:error, %Ash.Error.Forbidden{}} = result
  end

  test "returns no page content before a document is saved", %{scope: scope} do
    page = scope |> Page.ensure!("Home")

    assert {:ok, nil} = scope |> PageDocument.get_content(page, "main")
  end

  test "does not update unchanged page content", %{scope: scope} do
    page = scope |> Page.ensure!("Home")
    lexical_state = lexical_state("Same content", format: 0)
    content = %{lexical_state: lexical_state, search_text: "Same content"}

    assert :ok =
             scope
             |> Lex.DataCase.save_page_document(page, "main", document("first state"), content)

    [first_document] = Ash.read!(PageDocument, scope: scope)

    assert :ok =
             scope
             |> Lex.DataCase.save_page_document(
               page,
               "main",
               document("different yjs state"),
               content
             )

    [second_document] = Ash.read!(PageDocument, scope: scope)

    assert second_document.updated_at == first_document.updated_at
    assert second_document.yjs_state == first_document.yjs_state
  end

  test "persists formatting changes when searchable text is unchanged", %{scope: scope} do
    page = scope |> Page.ensure!("Home")

    assert :ok =
             scope
             |> Lex.DataCase.save_page_document(
               page,
               "main",
               document("text"),
               %{lexical_state: lexical_state("Text", format: 0), search_text: "Text"}
             )

    [first_document] = Ash.read!(PageDocument, scope: scope)

    assert :ok =
             scope
             |> Lex.DataCase.save_page_document(
               page,
               "main",
               document("text"),
               %{lexical_state: lexical_state("Text", format: 1), search_text: "Text"}
             )

    [second_document] = Ash.read!(PageDocument, scope: scope)

    refute second_document.content_hash == first_document.content_hash
  end

  test "persisting only Yjs state preserves existing page content", %{scope: scope} do
    page = scope |> Page.ensure!("Home")
    lexical_state = lexical_state("Searchable", format: 0)

    assert :ok =
             scope
             |> Lex.DataCase.save_page_document(
               page,
               "main",
               document("first"),
               %{lexical_state: lexical_state, search_text: "Searchable"}
             )

    assert :ok = page |> PageDocument.persist_collaboration("main", document("second"))

    [page_document] = Ash.read!(PageDocument, scope: scope)

    assert page_document.lexical_state == lexical_state
    assert page_document.search_text == "Searchable"
  end

  test "advances the page's last update when a document is persisted", %{scope: scope} do
    page = scope |> Page.ensure!("Home")

    assert [page_before_persist] = Page.list!(scope: scope)
    assert page_before_persist.last_updated_at == page.updated_at

    assert :ok = page |> PageDocument.persist_collaboration("main", document("first version"))

    assert [page_after_persist] = Page.list!(scope: scope)
    assert DateTime.after?(page_after_persist.last_updated_at, page.updated_at)
  end

  test "uses the newest persisted nested document", %{scope: scope} do
    page = scope |> Page.ensure!("Home")

    assert :ok = page |> PageDocument.persist_collaboration("main", document("main"))
    [main_document] = Ash.read!(PageDocument, scope: scope)

    assert :ok = page |> PageDocument.persist_collaboration("caption-1", document("caption"))

    page = Page.list!(scope: scope) |> List.first()

    latest_document =
      PageDocument
      |> Ash.Query.sort(updated_at: :desc)
      |> Ash.read_first!(scope: scope)

    assert DateTime.after?(latest_document.updated_at, main_document.updated_at)
    assert page.last_updated_at == latest_document.updated_at
  end

  test "keeps pages and nested document keys isolated", %{scope: scope} do
    first_page = scope |> Page.ensure!("first-page")
    second_page = scope |> Page.ensure!("second-page")

    assert :ok = first_page |> PageDocument.persist_collaboration("main", document("first main"))

    assert :ok =
             first_page
             |> PageDocument.persist_collaboration("caption-1", document("first caption"))

    assert :ok =
             second_page |> PageDocument.persist_collaboration("main", document("second main"))

    assert scope |> restored_text(first_page, "main") == "first main"
    assert scope |> restored_text(first_page, "caption-1") == "first caption"
    assert scope |> restored_text(second_page, "main") == "second main"
  end

  test "restoring a document without persisted state leaves it empty", %{scope: scope} do
    page = scope |> Page.ensure!("home")

    assert scope |> restored_text(page, "main") == ""
  end

  test "rejects invalid document keys", %{scope: scope} do
    page = scope |> Page.ensure!("home")

    assert {:error, _error} = page |> PageDocument.persist_collaboration("", document("text"))

    assert {:error, _error} =
             page
             |> PageDocument.persist_collaboration(String.duplicate("x", 256), document("text"))
  end

  defp document(text) do
    doc = Yex.Doc.new()
    doc |> Yex.Doc.get_text("content") |> Yex.Text.insert(0, text)
    doc
  end

  defp lexical_state(text, options) do
    %{
      "root" => %{
        "children" => [
          %{
            "children" => [
              %{
                "detail" => 0,
                "format" => Keyword.fetch!(options, :format),
                "mode" => "normal",
                "style" => "",
                "text" => text,
                "type" => "text",
                "version" => 1
              }
            ],
            "type" => "paragraph",
            "version" => 1
          }
        ],
        "type" => "root",
        "version" => 1
      }
    }
  end

  defp restored_text(scope, page, document_key) do
    doc = Yex.Doc.new()
    assert :ok = scope |> PageDocument.restore(page, document_key, doc)
    doc |> Yex.Doc.get_text("content") |> Yex.Text.to_string()
  end
end
