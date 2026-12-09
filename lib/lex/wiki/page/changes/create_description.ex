defmodule Lex.Wiki.Page.Changes.CreateDescription do
  use Ash.Resource.Change

  alias Lex.Wiki.Page

  @impl true
  def change(changeset, options, context) do
    foreign_key = Keyword.fetch!(options, :foreign_key)

    Ash.Changeset.after_action(changeset, fn _changeset, record ->
      attributes = %{foreign_key => record.id}
      opts = [actor: context.actor, tenant: record.space_id, authorize?: false]

      case Page |> Ash.Query.filter_input(attributes) |> Ash.read_one(opts) do
        {:ok, nil} ->
          with {:ok, _page} <- Ash.create(Page, attributes, [action: :create_for_variant] ++ opts) do
            {:ok, record}
          end

        {:ok, _page} ->
          {:ok, record}

        {:error, error} ->
          {:error, error}
      end
    end)
  end
end
