defmodule Lex.Accounts.MemberProfile do
  require Ash.Query

  alias Lex.Accounts.FormerMember
  alias Lex.Accounts.Membership

  def resolve_by_membership_ids(_scope, []), do: %{}

  def resolve_by_membership_ids(scope, ids) do
    active =
      Membership
      |> Ash.Query.filter(status == :active and id in ^ids)
      |> Ash.Query.select([:display_name, :slug])
      |> Ash.Query.load(:hue)
      |> Ash.read!(scope: scope)
      |> Map.new(&{&1.id, &1})

    missing_ids = Enum.reject(ids, &Map.has_key?(active, &1))

    former = scope |> FormerMember.numbers_by_membership_id(missing_ids)

    Map.merge(former, active)
  end

  def label(%Membership{display_name: name}), do: name || "Member"
  def label(%{former_number: number}), do: "Former member #{number}"
end
