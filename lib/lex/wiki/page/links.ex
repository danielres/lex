defmodule Lex.Wiki.Page.Links do
  @moduledoc false

  require Ash.Query
  require Logger

  alias Lex.Wiki.Page
  alias Lex.Wiki.Page.Links.Lexical
  alias Lex.Wiki.PageDocument
  alias Lex.Wiki.PageLink

  def refresh(space_id, page_id) do
    result =
      PageLink
      |> Ash.transact(
        fn -> update_records_from_saved_document(space_id, page_id) end,
        tenant: space_id
      )

    case result do
      {:ok, :ok} -> :ok
      {:error, error} -> log_failure(page_id, Exception.message(error))
    end
  rescue
    error -> log_failure(page_id, Exception.format(:error, error, __STACKTRACE__))
  end

  defp update_records_from_saved_document(space_id, page_id) do
    case PageDocument.saved_main_state(space_id, page_id) do
      {:ok, %{lexical_state: state}} -> update_records(space_id, page_id, state)
      {:ok, nil} -> :ok
      {:error, _error} = error -> error
    end
  end

  defp update_records(space_id, page_id, state) do
    document_target_ids = state |> Lexical.target_ids() |> MapSet.delete(page_id)

    with {:ok, record_target_ids} <- record_target_ids(space_id, page_id) do
      {additions, removals} =
        compute_additions_and_removals(document_target_ids, record_target_ids)

      persist(space_id, page_id, additions, removals)
    end
  end

  defp compute_additions_and_removals(document_target_ids, record_target_ids) do
    additions = MapSet.difference(document_target_ids, record_target_ids)
    removals = MapSet.difference(record_target_ids, document_target_ids)

    {MapSet.to_list(additions), MapSet.to_list(removals)}
  end

  defp record_target_ids(space_id, page_id) do
    query =
      PageLink
      |> Ash.Query.filter(source_page_id == ^page_id)
      |> Ash.Query.select([:target_page_id])

    with {:ok, records} <- Ash.read(query, tenant: space_id, authorize?: false) do
      {:ok, MapSet.new(records, & &1.target_page_id)}
    end
  end

  defp persist(space_id, page_id, additions, removals) do
    with {:ok, targets} <- find_targets(space_id, additions),
         :ok <- remove_records(space_id, page_id, removals) do
      insert_records(space_id, page_id, targets)
    end
  end

  defp find_targets(_space_id, []), do: {:ok, []}

  defp find_targets(space_id, ids) do
    Page
    |> Ash.Query.filter(id in ^ids)
    |> Ash.Query.sort(:id)
    |> Ash.Query.select([:id])
    |> Ash.read(tenant: space_id, authorize?: false)
  end

  defp remove_records(_space_id, _page_id, []), do: :ok

  defp remove_records(space_id, page_id, target_ids) do
    PageLink
    |> Ash.Query.filter(source_page_id == ^page_id and target_page_id in ^target_ids)
    |> Ash.bulk_destroy(:destroy, %{},
      tenant: space_id,
      authorize?: false,
      notify?: true,
      return_errors?: true,
      strategy: [:atomic]
    )
    |> result()
  end

  defp insert_records(_space_id, _page_id, []), do: :ok

  defp insert_records(space_id, page_id, targets) do
    attributes = Enum.map(targets, &%{source_page_id: page_id, target_page_id: &1.id})

    attributes
    |> Ash.bulk_create(PageLink, :create,
      tenant: space_id,
      authorize?: false,
      notify?: true,
      return_errors?: true
    )
    |> result()
  end

  defp result(%Ash.BulkResult{status: :success}), do: :ok
  defp result(%Ash.BulkResult{errors: errors}), do: {:error, Ash.Error.to_error_class(errors)}

  defp log_failure(page_id, message) do
    Logger.warning("Could not refresh links for page #{page_id}. #{message}")
  end
end
