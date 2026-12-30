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

  code_interface do
    define :schedule, args: [:source_id, :external_identity_id]
  end

  actions do
    defaults [:read, update: :*]

    create :schedule do
      accept [:source_id, :external_identity_id]
      change set_attribute(:next_check_at, &DateTime.utc_now/0)
      change set_attribute(:failures, 0)

      upsert? true
      upsert_identity :unique_verification
      upsert_fields [:next_check_at]
      return_skipped_upsert? true

      # Bring renewals forward without postponing due checks or overriding retry delays.
      upsert_condition expr(
                         failures == 0 and
                           (is_nil(next_check_at) or
                              next_check_at > upsert_conflict(:next_check_at))
                       )
    end
  end

  policies do
    policy always() do
      forbid_if always()
    end
  end

  attributes do
    uuid_v7_primary_key :id
    timestamps()
    attribute :last_update_date, :integer, public?: true
    attribute :last_update_id, :integer, public?: true
    attribute :next_check_at, :utc_datetime_usec, public?: true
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
