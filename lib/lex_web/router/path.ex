defmodule LexWeb.Router.Path do
  use LexWeb, :verified_routes

  alias Lex.Accounts.Membership
  alias Lex.Accounts.Presence
  alias Lex.Accounts.Space
  alias Lex.Scope
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page

  def to(%Space{} = space) do
    ~p"/#{space.slug}"
  end

  def to(%Scope{} = scope, %Membership{} = membership) do
    member(scope, membership.slug)
  end

  def to(%Scope{space: %{id: space_id}} = scope, %Presence{space_id: space_id} = presence) do
    member(scope, presence.membership_slug)
  end

  def to(%Scope{} = scope, %{former_number: number}) when is_integer(number) do
    ~p"/#{scope.space.slug}/members/former/#{number}"
  end

  def to(%Scope{} = scope, %Topic{} = topic) do
    ~p"/#{scope.space.slug}/topics/#{topic.slug}"
  end

  def to(%Scope{} = scope, %Page{} = page) do
    ~p"/#{scope.space.slug}/wiki/#{page.slug}"
  end

  def to(%Scope{} = scope, %Membership{} = member, number) do
    ~p"/#{scope.space.slug}/members/#{member.slug}/versions/#{number}"
  end

  def to(%Scope{} = scope, %Topic{} = topic, number) do
    ~p"/#{scope.space.slug}/topics/#{topic.slug}/versions/#{number}"
  end

  def to(%Scope{} = scope, %Page{} = page, number) do
    ~p"/#{scope.space.slug}/wiki/#{page.slug}/versions/#{number}"
  end

  def index(%Scope{} = scope, %Topic{}), do: topics(scope)
  def index(%Scope{} = scope, %Page{}), do: wiki(scope)

  def slug_prefix(%Topic{}), do: "/topics/"
  def slug_prefix(%Page{}), do: "/wiki/"

  def account, do: ~p"/account"
  def spaces, do: ~p"/"
  def sign_in, do: ~p"/sign-in"
  def dev_sign_in, do: ~p"/dev/auth/sign-in"
  def sign_out, do: ~p"/sign-out"

  def help(%Scope{} = scope) do
    ~p"/#{scope.space.slug}/help"
  end

  def onboarding(%Scope{} = scope) do
    ~p"/#{scope.space.slug}/join"
  end

  def revisions(%Scope{} = scope, %Membership{} = member) do
    ~p"/#{scope.space.slug}/members/#{member.slug}/versions"
  end

  def revisions(%Scope{} = scope, %Topic{} = topic) do
    ~p"/#{scope.space.slug}/topics/#{topic.slug}/versions"
  end

  def revisions(%Scope{} = scope, %Page{} = page) do
    ~p"/#{scope.space.slug}/wiki/#{page.slug}/versions"
  end

  def topics(%Scope{} = scope) do
    ~p"/#{scope.space.slug}/topics"
  end

  def admin(%Scope{} = scope) do
    ~p"/#{scope.space.slug}/admin"
  end

  def admin_privileges(%Scope{} = scope) do
    ~p"/#{scope.space.slug}/admin/privileges"
  end

  def members(%Scope{} = scope) do
    ~p"/#{scope.space.slug}/members"
  end

  def items(%Scope{} = scope) do
    ~p"/#{scope.space.slug}/items"
  end

  def items(scope, nil), do: items(scope)

  def items(%Scope{} = scope, slug) do
    ~p"/#{scope.space.slug}/items?filter=#{slug}"
  end

  def item(%Scope{} = scope, id) do
    ~p"/#{scope.space.slug}/items/#{id}"
  end

  def item_types(%Scope{} = scope) do
    ~p"/#{scope.space.slug}/items/types"
  end

  def item_type(%Scope{} = scope, id) do
    ~p"/#{scope.space.slug}/items/types/#{id}"
  end

  def wiki(%Scope{} = scope) do
    ~p"/#{scope.space.slug}/wiki"
  end

  def wiki(%Scope{} = scope, page_slug) do
    ~p"/#{scope.space.slug}/wiki/#{page_slug}"
  end

  def wiki_home(%Scope{} = scope) do
    ~p"/#{scope.space.slug}/wiki/home"
  end

  defp member(%Scope{} = scope, membership_slug) do
    ~p"/#{scope.space.slug}/members/#{membership_slug}"
  end
end
