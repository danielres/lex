defmodule Lex.Access.Account do
  @moduledoc "Private account details for the signed-in user."

  alias Lex.Accounts.ExternalIdentity
  alias Lex.Accounts.User
  alias Lex.Scope
  require Ash.Query

  def identities(%Scope{user: %User{id: id}} = scope) do
    ExternalIdentity
    |> Ash.Query.filter(user_id == ^id)
    |> Ash.Query.select([:provider, :name, :email, :email_verified, :subject])
    |> Ash.read!(scope: scope)
    |> Map.new(&{&1.provider, &1})
  end
end
