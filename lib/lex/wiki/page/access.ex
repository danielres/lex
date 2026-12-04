defmodule Lex.Wiki.Page.Access do
  alias Lex.Accounts.Membership
  alias Lex.Scope
  alias Lex.Wiki.Page

  def can_edit_page?(%Scope{} = scope, %Page{} = page) do
    is_binary(page.slug) and Membership.Access.can?(scope, :edit_pages) and
      page.space_id == scope.space.id
  end

  def can_edit_page?(%Scope{}, _page), do: false
end
