defmodule Lex.Wiki.DocumentAccess do
  alias Lex.Accounts.Membership
  alias Lex.Scope
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page

  def can_edit?(%Scope{space: %{id: space_id}} = scope, %Page{space_id: space_id} = page) do
    case page do
      %Page{membership_id: id} when not is_nil(id) ->
        with {:ok, membership} <- Ash.get(Membership, id, scope: scope, not_found_error?: false) do
          {:ok, Membership.can_edit_page?(scope, membership)}
        end

      %Page{topic_id: id} when not is_nil(id) ->
        with {:ok, topic} <- Ash.get(Topic, id, scope: scope, not_found_error?: false) do
          {:ok, Topic.can_edit_page?(scope, topic)}
        end

      %Page{} ->
        {:ok, Page.can_edit_page?(scope, page)}
    end
  end

  def can_edit?(%Scope{}, _page), do: {:ok, false}
end
