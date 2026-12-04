defmodule Lex.Wiki.PageRevisionTest do
  use Lex.DataCase

  alias Lex.Accounts.Membership
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageRevision

  setup do
    {:ok, scope: create_scope()}
  end

  test "stores immutable semantic revisions and skips consecutive duplicates", %{scope: scope} do
    page = scope |> Page.ensure!("Home")
    first_state = lexical_state("First version")
    second_state = lexical_state("Second version")

    assert {:ok, :saved} =
             scope
             |> Lex.DataCase.save_page_revision(
               page,
               %{lexical_state: first_state, search_text: "First version"},
               nil
             )

    assert {:ok, :unchanged} =
             scope
             |> Lex.DataCase.save_page_revision(
               page,
               %{lexical_state: first_state, search_text: "First version"},
               nil
             )

    assert {:ok, :saved} =
             scope
             |> Lex.DataCase.save_page_revision(
               page,
               %{lexical_state: second_state, search_text: "Second version"},
               nil
             )

    [second_revision, first_revision] = scope |> PageRevision.list!(page)

    assert second_revision.number == 2
    assert second_revision.lexical_state == second_state
    assert second_revision.search_text == "Second version"
    assert first_revision.number == 1
    assert first_revision.lexical_state == first_state
    assert first_revision.search_text == "First version"
  end

  test "records the saving user and distinct contributors", %{scope: scope} do
    page = scope |> Page.ensure!("Home")
    user = create_user("Contributor")
    {:ok, invitation} = scope |> Membership.invite(user.id)
    contributor_scope = %{scope | user: user, membership: invitation}
    {:ok, contributor} = contributor_scope |> Membership.accept(invitation, "Contributor")

    assert {:ok, :saved} =
             scope
             |> Lex.DataCase.save_page_revision(
               page,
               %{
                 contributor_membership_ids: [contributor.id],
                 lexical_state: lexical_state("Collaborative version"),
                 search_text: "Collaborative version"
               },
               nil
             )

    [revision] = scope |> PageRevision.list!(page)

    assert revision.saved_by_membership.id == scope.membership.id
    assert Enum.map(revision.contributors, & &1.id) == [contributor.id]
  end

  test "numbers revisions independently for each page", %{scope: scope} do
    first_page = scope |> Page.ensure!("First Page")
    second_page = scope |> Page.ensure!("Second Page")

    assert {:ok, :saved} =
             scope
             |> Lex.DataCase.save_page_revision(
               first_page,
               %{lexical_state: lexical_state("First"), search_text: "First"},
               nil
             )

    assert {:ok, :saved} =
             scope
             |> Lex.DataCase.save_page_revision(
               second_page,
               %{lexical_state: lexical_state("Second"), search_text: "Second"},
               nil
             )

    [first_revision] = scope |> PageRevision.list!(first_page)
    [second_revision] = scope |> PageRevision.list!(second_page)

    assert first_revision.number == 1
    assert second_revision.number == 1
  end

  test "records restore provenance and requires the source revision to belong to the page", %{
    scope: scope
  } do
    page = scope |> Page.ensure!("Home")
    other_page = scope |> Page.ensure!("Other Page")
    first_state = lexical_state("First version")

    assert {:ok, :saved} =
             scope
             |> Lex.DataCase.save_page_revision(
               page,
               %{lexical_state: first_state, search_text: "First version"},
               nil
             )

    [source_revision] = scope |> PageRevision.list!(page)

    assert {:ok, :saved} =
             scope
             |> Lex.DataCase.save_page_revision(
               page,
               %{
                 lexical_state: lexical_state("Restored version"),
                 search_text: "Restored version"
               },
               source_revision.id
             )

    [restored_revision, ^source_revision] = scope |> PageRevision.list!(page)
    assert restored_revision.restored_from_revision_id == source_revision.id

    assert {:error, _error} =
             scope
             |> Lex.DataCase.save_page_revision(
               other_page,
               %{lexical_state: lexical_state("Invalid"), search_text: "Invalid"},
               source_revision.id
             )

    assert scope |> PageRevision.list!(other_page) == []
  end

  defp lexical_state(text) do
    %{
      "root" => %{
        "children" => [
          %{
            "children" => [
              %{
                "detail" => 0,
                "format" => 0,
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
end
