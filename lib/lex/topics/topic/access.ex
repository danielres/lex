defmodule Lex.Topics.Topic.Access do
  alias Lex.Accounts.Membership
  alias Lex.Scope
  alias Lex.Topics.Topic

  def can_edit_page?(%Scope{} = scope, %Topic{} = topic) do
    Membership.Access.can?(scope, :edit_topics) and topic.space_id == scope.space.id
  end

  def can_edit_page?(%Scope{}, _topic), do: false
end
