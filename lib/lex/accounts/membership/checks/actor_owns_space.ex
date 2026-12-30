defmodule Lex.Accounts.Membership.Checks.ActorOwnsSpace do
  use Ash.Policy.SimpleCheck

  alias Lex.Accounts.Membership.Permissions

  def describe(_options), do: "the viewer owns the current space"

  def match?(%{id: actor_id}, %{subject: %{tenant: space_id}}, _options)
      when not is_nil(space_id) do
    actor_id |> Permissions.check_owner(space_id)
  end

  def match?(_actor, _context, _options), do: {:ok, false}
end
