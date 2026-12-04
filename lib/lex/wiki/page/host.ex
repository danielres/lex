defmodule Lex.Wiki.Page.Host do
  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page

  def can_edit_page?(scope, %Page{} = page), do: Page.can_edit_page?(scope, page)
  def can_edit_page?(scope, %Topic{} = topic), do: Topic.can_edit_page?(scope, topic)

  def can_edit_page?(scope, %Membership{} = membership),
    do: Membership.can_edit_page?(scope, membership)

  def can_edit_page?(_scope, nil), do: false

  def prepare_page(scope, %Page{} = page) do
    if scope |> can_edit_page?(page), do: {:ok, page}, else: {:error, :editing_not_permitted}
  end

  def prepare_page(scope, %Topic{} = topic) do
    with {:ok, current} <- Ash.get(Topic, topic.id, scope: scope) do
      scope |> Page.ensure_description(current)
    end
  end

  def prepare_page(scope, %Membership{} = membership) do
    with {:ok, current} <- Ash.get(Membership, membership.id, scope: scope) do
      scope |> Page.ensure_description(current)
    end
  end

  def prepare_page(_scope, nil), do: {:error, :editing_not_permitted}
end
