defmodule Lex.Wiki.Page.Host do
  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page

  def can_edit_page?(scope, %Page{} = page), do: Page.can_edit_page?(scope, page)
  def can_edit_page?(scope, %Topic{} = topic), do: Topic.Access.can_edit_page?(scope, topic)

  def can_edit_page?(scope, %Membership{} = membership),
    do: Membership.Access.can_edit_page?(scope, membership)

  def can_edit_page?(_scope, nil), do: false

  def prepare_page(scope, %Page{} = page) do
    if scope |> can_edit_page?(page), do: {:ok, page}, else: {:error, :editing_not_permitted}
  end

  def prepare_page(scope, %Topic{} = topic), do: prepare_description(scope, topic)
  def prepare_page(scope, %Membership{} = member), do: prepare_description(scope, member)
  def prepare_page(_scope, nil), do: {:error, :editing_not_permitted}

  defp prepare_description(scope, host) do
    with {:ok, current} <- Ash.get(host.__struct__, host.id, scope: scope),
         true <- scope |> can_edit_page?(current) do
      scope |> Page.description(current)
    else
      false -> {:error, :editing_not_permitted}
      error -> error
    end
  end
end
