defmodule Lex.Wiki.Page.Save do
  @moduledoc false

  require Ash.Query

  alias Lex.Accounts.Membership
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageDocument
  alias Lex.Wiki.PageRevision

  def run(scope, page, snapshots, metadata) do
    case Enum.find(snapshots, &(&1.document_key == "main")) do
      nil -> {:error, :missing_main_document_snapshot}
      main ->
        search_text =
          snapshots
          |> Enum.map(&String.trim(&1.search_text))
          |> Enum.reject(&(&1 == ""))
          |> Enum.join("\n")

        metadata = Map.merge(metadata, %{lexical_state: main.lexical_state, search_text: search_text})
        persist(scope, page, snapshots, metadata)
    end
  end

  defp persist(scope, page, snapshots, metadata) do
    space_id = scope.space.id

    Ash.transact(Page, fn ->
      with {:ok, %Lex.Scope{} = current_scope} <-
             Membership.Access.fetch_scope(scope.user, space_id),
           {:ok, %Page{} = current_page} <-
             Page.get(page.id, scope: current_scope, lock: :for_update, not_found_error?: false),
           {:ok, host} <- current_scope |> Page.host(current_page),
           true <- current_scope |> Page.Host.can_edit_page?(host),
           :ok <- validate_source(current_scope, current_page, metadata.restored_from_revision_id),
           {:ok, counts} <- save_documents(current_scope, current_page, snapshots),
           {:ok, revision} <-
             record(current_scope, current_page, metadata, metadata.restored_from_revision_id) do
        Map.put(counts, :revision, revision)
      else
        {:ok, nil} -> {:error, :editing_not_permitted}
        false -> {:error, :editing_not_permitted}
        {:error, _reason} = error -> error
      end
    end, tenant: space_id)
  end

  defp save_documents(scope, page, snapshots) do
    Enum.reduce_while(snapshots, {:ok, %{saved: 0, unchanged: 0}}, fn snapshot, {:ok, counts} ->
      case save_document(scope, page, snapshot) do
        {:ok, status} -> {:cont, {:ok, Map.update!(counts, status, &(&1 + 1))}}
        {:error, reason} -> {:halt, {:error, {:document_save_failed, snapshot.document_key, reason}}}
      end
    end)
  end

  defp save_document(scope, page, snapshot) do
    %{document_key: key, lexical_state: state, search_text: text, yjs_state: yjs} = snapshot
    hash = content_hash(state)

    with {:ok, content} <- PageDocument.get_content(scope, page, key) do
      if match?(%{content_hash: ^hash}, content) do
        {:ok, :unchanged}
      else
        with {:ok, _document} <- write_document(scope, page, key, yjs, state, text, hash) do
          {:ok, :saved}
        end
      end
    end
  end

  defp record(
        scope,
        page,
        %{lexical_state: lexical_state, search_text: search_text} = content,
        restored_from_revision_id
      ) do
    content_hash = content_hash(lexical_state)
    contributor_membership_ids = Map.get(content, :contributor_membership_ids, [])

    with {:ok, latest_revision} <- scope |> latest(page) do
      if latest_revision != nil and latest_revision.content_hash == content_hash do
        {:ok, :unchanged}
      else
        scope
        |> create(
          page,
          lexical_state,
          search_text,
          content_hash,
          restored_from_revision_id,
          contributor_membership_ids
        )
        |> case do
          {:ok, _revision} -> {:ok, :saved}
          {:error, error} -> {:error, error}
        end
      end
    end
  end

  defp latest(scope, page) do
    PageRevision
    |> Ash.Query.filter(page_id == ^page.id)
    |> Ash.Query.sort(number: :desc)
    |> Ash.read_first(scope: scope)
  end

  defp validate_source(_scope, _page, nil), do: :ok

  defp validate_source(scope, page, revision_id) do
    scope
    |> PageRevision.get(page, revision_id)
    |> case do
      {:ok, nil} -> invalid_source(revision_id)
      {:ok, _revision} -> :ok
      {:error, error} -> {:error, error}
    end
  end

  defp invalid_source(revision_id) do
    error =
      Ash.Error.Changes.InvalidAttribute.exception(
        field: :restored_from_revision_id,
        value: revision_id,
        message: "does not exist"
      )

    {:error, Ash.Error.to_error_class(error)}
  end

  defp write_document(
         scope,
         page,
         document_key,
         yjs_state,
         lexical_state,
         search_text,
         content_hash
       ) do
    PageDocument
    |> Ash.Changeset.for_create(
      :save,
      %{
        content_hash: content_hash,
        document_key: document_key,
        lexical_state: lexical_state,
        page_id: page.id,
        search_text: search_text,
        yjs_state: yjs_state
      },
      scope: scope
    )
    |> Ash.create(authorize?: false)
  end

  defp create(
         scope,
         page,
         lexical_state,
         search_text,
         content_hash,
         restored_from_revision_id,
         contributor_membership_ids
       ) do
    PageRevision
    |> Ash.Changeset.for_create(
      :create,
      %{
        contributor_membership_ids: contributor_membership_ids,
        content_hash: content_hash,
        lexical_state: lexical_state,
        page_id: page.id,
        restored_from_revision_id: restored_from_revision_id,
        search_text: search_text
      },
      scope: scope
    )
    |> Ash.create(authorize?: false)
  end

  defp content_hash(lexical_state) do
    lexical_state
    |> :erlang.term_to_binary([:deterministic])
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end
end
