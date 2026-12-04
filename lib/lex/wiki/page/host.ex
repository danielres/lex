defmodule Lex.Wiki.Page.Host do
  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page

  def can_edit_page?(scope, %Page{} = page), do: Page.can_edit_page?(scope, page)
  def can_edit_page?(scope, %Topic{} = topic), do: Topic.can_edit_page?(scope, topic)

  def can_edit_page?(scope, %Membership{} = membership),
    do: Membership.can_edit_page?(scope, membership)

  def can_edit_page?(_scope, nil), do: false
end
