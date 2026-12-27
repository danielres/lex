defmodule Lex.Access.SpaceSource do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Access,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table "access_space_sources"
    repo Lex.Repo
  end

  actions do
    defaults [:read, create: :*, update: :*]
  end

  policies do
    policy always() do
      forbid_if always()
    end
  end

  attributes do
    uuid_v7_primary_key :id
    timestamps()
    attribute :connected_by_user_id, :uuid, public?: true, allow_nil?: false
    attribute :disabled_at, :utc_datetime_usec, public?: true, allow_nil?: true
  end

  relationships do
    belongs_to :source, Lex.Access.Source, attribute_public?: true, allow_nil?: false
    belongs_to :space, Lex.Accounts.Space, attribute_public?: true, allow_nil?: false
  end

  identities do
    identity :unique_space_source, [:source_id, :space_id]
  end
end
