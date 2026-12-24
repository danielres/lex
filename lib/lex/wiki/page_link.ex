defmodule Lex.Wiki.PageLink do
  @moduledoc false

  require Ash.Query

  alias Lex.Wiki.Page

  use Ash.Resource,
    domain: Lex.Wiki,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    notifiers: [Ash.Notifier.PubSub]

  postgres do
    table "page_links"
    repo Lex.Repo

    custom_indexes do
      index [:space_id, :source_page_id]
      index [:space_id, :target_page_id, :source_page_id]
    end

    references do
      reference :source_page,
        on_delete: :delete,
        match_with: [space_id: :space_id],
        match_type: :full

      reference :target_page,
        on_delete: :delete,
        match_with: [space_id: :space_id],
        match_type: :full
    end
  end

  actions do
    defaults [:read]

    create :create do
      public? false
      accept [:source_page_id, :target_page_id]
    end

    destroy :destroy do
      public? false
    end
  end

  policies do
    policy action_type(:read) do
      forbid_unless can_read(:source_page)
      authorize_if can_read(:target_page)
    end

    policy action_type([:create, :destroy]) do
      forbid_if always()
    end
  end

  pub_sub do
    module Phoenix.PubSub
    name Lex.PubSub
    prefix "wiki"

    publish :create, ["pages", :space_id]
    publish :destroy, ["pages", :space_id]
  end

  multitenancy do
    strategy :attribute
    attribute :space_id
  end

  relationships do
    belongs_to :space, Lex.Accounts.Space, allow_nil?: false
    belongs_to :source_page, Page, allow_nil?: false, primary_key?: true
    belongs_to :target_page, Page, allow_nil?: false, primary_key?: true
  end

  def outgoing(scope) do
    __MODULE__
    |> Ash.Query.filter(is_nil(source_page.topic_id) and is_nil(source_page.membership_id))
    |> Ash.Query.load([:source_page, target_page: [:topic, :membership]])
    |> Ash.read(scope: scope)
  end
end
