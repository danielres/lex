defmodule Lex.Wiki.Page.Save do
  @moduledoc false

  require Ash.Query

  alias Lex.Accounts.Membership
  alias Lex.Wiki.Page
  alias Lex.Wiki.Page.Links
  alias Lex.Wiki.PageDocument
  alias Lex.Wiki.PageRevision

  def run(scope, page, snapshots, metadata) do
    case Enum.find(snapshots, &(&1.document_key == "main")) do
      nil ->
        {:error, :missing_main_document_snapshot}

      main ->
        search_text =
          snapshots
          |> Enum.map(&String.trim(&1.search_text))
          |> Enum.reject(&(&1 == ""))
          |> Enum.join("\n")

        metadata =
          Map.merge(metadata, %{lexical_state: main.lexical_state, search_text: search_text})

        with :ok <- persist(scope, page, snapshots, metadata) do
          Links.refresh(scope.space.id, page.id)
          :ok
        end
    end
  end

  defp persist(scope, page, snapshots, metadata) do
    space_id = scope.space.id

    Ash.transact(
      Page,
      fn ->
        with {:ok, %Lex.Scope{} = scope} <-
               Membership.Permissions.fetch_scope(scope.user, space_id),
             {:ok, %Page{} = current_page} <-
               Page.get(page.id,
                 scope: scope,
                 lock: "FOR NO KEY UPDATE",
                 not_found_error?: false
               ),
             {:ok, host} <- scope |> Page.host(current_page),
             true <- scope |> Page.Host.can_edit_page?(host),
             :ok <-
               validate_source(scope, current_page, metadata.restored_from_revision_id),
             :ok <- save_documents(scope, current_page, snapshots) do
          scope |> record(current_page, metadata)
        else
          {:ok, nil} -> {:error, :editing_not_permitted}
          false -> {:error, :editing_not_permitted}
          {:error, _reason} = error -> error
        end
      end,
      tenant: space_id
    )
    |> case do
      {:ok, :ok} -> :ok
      {:error, _reason} = error -> error
    end
  end

  defp save_documents(scope, page, snapshots) do
    Enum.reduce_while(snapshots, :ok, fn snapshot, :ok ->
      case save_document(scope, page, snapshot) do
        :ok ->
          {:cont, :ok}

        {:error, reason} ->
          {:halt, {:error, {:document_save_failed, snapshot.document_key, reason}}}
      end
    end)
  end

  defp save_document(scope, page, snapshot) do
    key = snapshot.document_key
    hash = content_hash(snapshot.lexical_state)

    case scope |> PageDocument.get_content(page, key) do
      {:ok, %{content_hash: ^hash}} -> :ok
      {:ok, _content} -> scope |> write_document(page, snapshot, hash)
      {:error, _reason} = error -> error
    end
  end

  defp record(scope, page, metadata) do
    hash = content_hash(metadata.lexical_state)

    case scope |> latest(page) do
      {:ok, %{content_hash: ^hash}} ->
        :ok

      {:ok, revision} ->
        number = if revision, do: revision.number + 1, else: 1
        scope |> create_revision(page, metadata, hash, number)

      {:error, _reason} = error ->
        error
    end
  end

  defp latest(scope, page) do
    PageRevision
    |> Ash.Query.filter(page_id == ^page.id)
    |> Ash.Query.sort(number: :desc)
    |> Ash.Query.select([:number, :content_hash])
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

  defp write_document(scope, page, snapshot, hash) do
    changes = %{
      content_hash: hash,
      document_key: snapshot.document_key,
      lexical_state: snapshot.lexical_state,
      page_id: page.id,
      search_text: snapshot.search_text,
      yjs_state: snapshot.yjs_state
    }

    PageDocument
    |> Ash.Changeset.for_create(:save, changes, scope: scope)
    |> Ash.create(authorize?: false)
    |> case do
      {:ok, _document} -> :ok
      {:error, _reason} = error -> error
    end
  end

  defp create_revision(scope, page, metadata, hash, number) do
    changes = %{
      contributor_membership_ids: Map.get(metadata, :contributor_membership_ids, []),
      content_hash: hash,
      lexical_state: metadata.lexical_state,
      number: number,
      page_id: page.id,
      restored_from_revision_id: metadata.restored_from_revision_id,
      search_text: metadata.search_text
    }

    PageRevision
    |> Ash.Changeset.for_create(:create, changes, scope: scope)
    |> Ash.create(authorize?: false)
    |> case do
      {:ok, _revision} -> :ok
      {:error, _reason} = error -> error
    end
  end

  defp content_hash(lexical_state) do
    lexical_state
    |> :erlang.term_to_binary([:deterministic])
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end
end
