defmodule Lex.Access.Verification do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Access,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table "access_verifications"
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
    attribute :next_check_at, :utc_datetime_usec, public?: true, allow_nil?: false
    attribute :failures, :integer, public?: true, allow_nil?: false
  end

  relationships do
    belongs_to :source, Lex.Access.Source, attribute_public?: true, allow_nil?: false

    belongs_to :external_identity, Lex.Accounts.ExternalIdentity,
      attribute_public?: true,
      allow_nil?: false
  end

  identities do
    identity :unique_verification, [:source_id, :external_identity_id]
  end
end
