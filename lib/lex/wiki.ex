defmodule Lex.Wiki do
  use Ash.Domain, extensions: [AshPaperTrail.Domain, AshAdmin.Domain]

  admin do
    show? true
  end

  resources do
    resource Lex.Wiki.Page
    resource Lex.Wiki.Page.Version
    resource Lex.Wiki.PageDocument
    resource Lex.Wiki.PageLink
    resource Lex.Wiki.PageRevision
    resource Lex.Wiki.PageRevisionContributor
  end

  def subscribe(%Lex.Scope{space: %{id: space_id}}) do
    Phoenix.PubSub.subscribe(Lex.PubSub, "wiki:pages:#{space_id}")
  end
end
