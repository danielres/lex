defmodule Lex.Wiki.PageTenantTest do
  use Lex.DataCase

  require Ash.Query

  alias Lex.Wiki.Page
  alias Lex.Wiki.PageDocument
  alias Lex.Wiki.PageRevision
  alias Lex.Wiki.PageRevisionContributor

  setup do
    first_scope = create_scope("First Space", create_user("First Owner"))
    second_scope = create_scope("Second Space", create_user("Second Owner"))
    page = first_scope |> Page.ensure!("Tenant Boundary")

    content = %{
      contributor_membership_ids: [first_scope.membership.id],
      lexical_state: %{},
      search_text: "Tenant Boundary"
    }

    :ok = save_page_revision(first_scope, page, content, nil)

    {:ok, first_scope: first_scope, page: page, second_scope: second_scope}
  end

  test "page documents stay within their parent page's space", context do
    %{first_scope: first_scope, page: page, second_scope: second_scope} = context

    document =
      PageDocument
      |> Ash.Query.filter(page_id == ^page.id and document_key == "main")
      |> Ash.read_one!(scope: first_scope)

    assert {:ok, nil} =
             Ash.get(PageDocument, document.id,
               not_found_error?: false,
               scope: second_scope
             )

    assert {:error, error} =
             PageDocument
             |> Ash.Changeset.for_create(
               :persist,
               %{document_key: "foreign", page_id: page.id, yjs_state: <<0, 0>>},
               scope: second_scope
             )
             |> Ash.create(authorize?: false)

    assert Exception.message(error) =~ "does not belong to this space"
  end

  test "page revisions stay within their parent page's space", context do
    %{first_scope: first_scope, page: page, second_scope: second_scope} = context
    [revision] = first_scope |> PageRevision.list!(page)

    assert {:ok, nil} =
             Ash.get(PageRevision, revision.id,
               not_found_error?: false,
               scope: second_scope
             )

    assert {:error, error} =
             PageRevision
             |> Ash.Changeset.for_create(
               :create,
               %{
                 content_hash: revision.content_hash,
                 lexical_state: revision.lexical_state,
                 number: revision.number,
                 page_id: page.id,
                 search_text: revision.search_text
               },
               scope: second_scope
             )
             |> Ash.create(authorize?: false)

    assert Exception.message(error) =~ "does not belong to this space"
  end

  test "revision contributors stay within their revision's space", context do
    %{first_scope: first_scope, page: page, second_scope: second_scope} = context
    [revision] = first_scope |> PageRevision.list!(page)
    contributor_id = %{page_revision_id: revision.id, membership_id: first_scope.membership.id}

    assert {:ok, %PageRevisionContributor{}} =
             Ash.get(PageRevisionContributor, contributor_id, scope: first_scope)

    assert {:ok, nil} =
             Ash.get(
               PageRevisionContributor,
               contributor_id,
               not_found_error?: false,
               scope: second_scope
             )

    assert {:error, error} =
             PageRevisionContributor
             |> Ash.Changeset.for_create(
               :create,
               %{page_revision_id: revision.id, membership_id: second_scope.membership.id},
               scope: second_scope
             )
             |> Ash.create(authorize?: false)

    assert Exception.message(error) =~ "does not belong to this space"
  end
end
