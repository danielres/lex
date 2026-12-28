defmodule Lex.Accounts.Membership.Checks.HasPrivilege do
  use Ash.Policy.SimpleCheck

  alias Lex.Accounts.Membership.Permissions

  @impl true
  def describe(options), do: "actor has the #{options[:privilege]} privilege"

  @impl true
  def match?(%{id: _id} = actor, %{subject: %{tenant: space_id}}, options)
      when not is_nil(space_id) do
    actor |> Permissions.check_privilege(space_id, options[:privilege])
  end

  def match?(_actor, _context, _options), do: {:ok, false}
end
