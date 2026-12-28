defmodule Lex.Wiki.Page.Host do
  alias Lex.Accounts.Membership
  alias Lex.Scope
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page

  def can_edit_page?(%Scope{} = scope, %Page{} = page) do
    is_binary(page.slug) and Membership.Permissions.can?(scope, :author_shared_content) and
      page.space_id == scope.space.id
  end

  def can_edit_page?(%Scope{} = scope, %Topic{} = topic) do
    Membership.Permissions.can?(scope, :edit_topics) and topic.space_id == scope.space.id
  end

  def can_edit_page?(%Scope{} = scope, %Membership{} = profile) do
    privileges = Membership.Permissions.effective_privileges(scope)
    can_edit_all? = :edit_all_member_pages in privileges
    can_edit_own? = :edit_own_member_page in privileges and profile.user_id == scope.user.id

    (can_edit_all? or can_edit_own?) and profile.space_id == scope.space.id
  end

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
