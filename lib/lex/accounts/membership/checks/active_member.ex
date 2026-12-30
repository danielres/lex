defmodule Lex.Accounts.Membership.Checks.ActiveMember do
  use Ash.Policy.SimpleCheck

  alias Lex.Accounts.Membership.Permissions

  @impl true
  def describe(_options), do: "actor is an active member"

  @impl true
  def match?(%{id: actor_id}, %{subject: %{tenant: space_id}}, _options)
      when not is_nil(space_id) do
    actor_id |> Permissions.check_active_member(space_id)
  end

  def match?(_actor, _context, _options), do: {:ok, false}
end
