defmodule Lex.Access.Source do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Access,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table "access_sources"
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
    attribute :last_update_id, :integer, public?: true
    attribute :provider, :atom, public?: true, allow_nil?: false
    attribute :subject, :string, public?: true, allow_nil?: false
    attribute :title, :string, public?: true, allow_nil?: false
    attribute :claimed_by_user_id, :uuid, public?: true, allow_nil?: true
    attribute :claimed_at, :utc_datetime_usec, public?: true, allow_nil?: true
    attribute :disabled_at, :utc_datetime_usec, public?: true, allow_nil?: true
    attribute :available, :boolean, public?: true, allow_nil?: false
  end

  relationships do
    has_many :grants, Lex.Access.Grant, destination_attribute: :source_id
    has_many :connections, Lex.Access.SpaceSource, destination_attribute: :source_id
  end

  identities do
    identity :unique_source, [:provider, :subject]
  end
end
