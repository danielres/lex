defmodule LexWeb.ConnCase do
  @moduledoc """
  This module defines the test case to be used by
  tests that require setting up a connection.

  Such tests rely on `Phoenix.ConnTest` and also
  import other functionality to make it easier
  to build common data structures and query the data layer.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. If you are using
  PostgreSQL, you can even run database tests asynchronously
  by setting `use LexWeb.ConnCase, async: true`, although
  this option is not recommended for other databases.
  """

  use ExUnit.CaseTemplate

  using do
    quote do
      # The default endpoint for testing
      @endpoint LexWeb.Endpoint

      use LexWeb, :verified_routes

      # Import conveniences for testing with connections
      import Plug.Conn
      import Phoenix.ConnTest
      import LexWeb.ConnCase
    end
  end

  setup tags do
    Lex.DataCase.setup_sandbox(tags)
    {:ok, conn: Phoenix.ConnTest.build_conn()}
  end

  def set_test_env(name, value) do
    previous = System.get_env(name)
    System.put_env(name, value)

    ExUnit.Callbacks.on_exit(fn ->
      if previous, do: System.put_env(name, previous), else: System.delete_env(name)
    end)
  end

  def enable_google_auth do
    set_test_env("GOOGLE_CLIENT_ID", "client")
    set_test_env("GOOGLE_CLIENT_SECRET", "secret")
  end

  def authenticate(%{conn: conn}) do
    current_user = Lex.DataCase.create_user()
    conn = log_in_user(conn, current_user)

    {:ok, conn: conn, current_user: current_user}
  end

  def log_in_user(conn, user) do
    {:ok, token, _claims} = AshAuthentication.Jwt.token_for_user(user)
    user = Ash.Resource.put_metadata(user, :token, token)

    conn
    |> Plug.Test.init_test_session(%{})
    |> AshAuthentication.Plug.Helpers.store_in_session(user)
  end

  defdelegate create_scope(name \\ "Test Space", current_user \\ Lex.DataCase.create_user()),
    to: Lex.DataCase

  defdelegate grant_access(scope, user), to: Lex.DataCase

  defdelegate create_user(display_name \\ "Test User"), to: Lex.DataCase
end
