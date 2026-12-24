defmodule LexWeb.PageReference do
  @moduledoc false

  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias LexWeb.Components.IconFor
  alias LexWeb.Router.Path

  def from_page(scope, %Page{topic_id: nil, membership_id: nil} = page),
    do: build(scope, page.id, "wiki", page, page.name)

  def from_page(scope, %Page{topic: %Topic{} = topic} = page),
    do: build(scope, page.id, "topic", topic, topic.name)

  def from_page(scope, %Page{membership: %Membership{status: :active} = member} = page),
    do: build(scope, page.id, "member", member, member.display_name)

  def from_page(_scope, %Page{}), do: nil

  defp build(scope, id, kind, %{slug: slug} = target, title)
       when is_binary(slug) and is_binary(title) do
    %{
      id: id,
      kind: kind,
      icon: IconFor.name_for(target),
      path: Path.to(scope, target),
      slug: slug,
      title: title
    }
  end

  defp build(_scope, _id, _kind, _target, _title), do: nil
end
