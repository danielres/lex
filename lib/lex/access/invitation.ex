defmodule Lex.Access.Invitation do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Access,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer]

  postgres do
    table "access_invitations"
    repo Lex.Repo

    custom_indexes do
      index [:space_id, :email], unique: true, where: "revoked_at IS NULL"
    end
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
    attribute :email, :ci_string, public?: true, allow_nil?: false
    attribute :invited_by_user_id, :uuid, public?: true, allow_nil?: false
    attribute :accepted_by_user_id, :uuid, public?: true, allow_nil?: true
    attribute :accepted_at, :utc_datetime_usec, public?: true, allow_nil?: true
    attribute :revoked_at, :utc_datetime_usec, public?: true, allow_nil?: true
  end

  relationships do
    belongs_to :space, Lex.Accounts.Space, attribute_public?: true, allow_nil?: false
  end
end
