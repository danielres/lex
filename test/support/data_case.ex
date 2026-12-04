defmodule Lex.DataCase do
  @moduledoc """
  This module defines the setup for tests requiring
  access to the application's data layer.

  You may define functions here to be used as helpers in
  your tests.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. If you are using
  PostgreSQL, you can even run database tests asynchronously
  by setting `use Lex.DataCase, async: true`, although
  this option is not recommended for other databases.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      alias Lex.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import Lex.DataCase
    end
  end

  setup tags do
    Lex.DataCase.setup_sandbox(tags)
    :ok
  end

  @doc """
  Sets up the sandbox based on the test tags.
  """
  def setup_sandbox(tags) do
    pid = Ecto.Adapters.SQL.Sandbox.start_owner!(Lex.Repo, shared: not tags[:async])
    on_exit(fn -> Ecto.Adapters.SQL.Sandbox.stop_owner(pid) end)
  end

  def create_user(display_name \\ "Test User") do
    Ash.Seed.seed!(Lex.Accounts.User, %{display_name: display_name, hue: 200})
  end

  def create_scope(name \\ "Test Space", current_user \\ create_user()) do
    scope = %Lex.Scope{user: current_user}
    space = Lex.Accounts.Space.create!(%{name: name}, scope: scope)
    scope = %{scope | space: space}
    {:ok, membership} = scope |> Lex.Accounts.Membership.get()

    {:ok, membership} =
      scope |> Lex.Accounts.Membership.accept(membership, current_user.display_name)

    %{scope | membership: membership}
  end

  @doc """
  A helper that transforms changeset errors into a map of messages.

      assert {:error, changeset} = Accounts.create_user(%{password: "short"})
      assert "password is too short" in errors_on(changeset).password
      assert %{password: ["password is too short"]} = errors_on(changeset)

  """
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end

  def save_page_document(scope, page, key, doc, content) do
    {:ok, yjs_state} = Yex.encode_state_as_update(doc)
    snapshot = Map.merge(content, %{document_key: key, yjs_state: yjs_state})

    snapshots =
      if key == "main" do
        [snapshot]
      else
        [%{snapshot | document_key: "main", lexical_state: %{}, search_text: ""}, snapshot]
      end

    case Lex.Wiki.Page.save(scope, page, snapshots, page_save_metadata(%{}, nil)) do
      {:ok, %{saved: 0}} -> {:ok, :unchanged}
      {:ok, _counts} -> {:ok, :saved}
      {:error, _reason} = error -> error
    end
  end

  def save_page_revision(scope, page, content, restored_from_revision_id) do
    {:ok, yjs_state} = Yex.Doc.new() |> Yex.encode_state_as_update()
    snapshot = Map.merge(content, %{document_key: "main", yjs_state: yjs_state})

    case Lex.Wiki.Page.save(scope, page, [snapshot], page_save_metadata(content, restored_from_revision_id)) do
      {:ok, %{revision: status}} -> {:ok, status}
      {:error, _reason} = error -> error
    end
  end

  defp page_save_metadata(content, restored_from_revision_id) do
    %{
      contributor_membership_ids: Map.get(content, :contributor_membership_ids, []),
      restored_from_revision_id: restored_from_revision_id
    }
  end
end
