defmodule Lex.Access.Grant do
  use Ash.Resource,
    otp_app: :lex,
    domain: Lex.Access,
    data_layer: AshPostgres.DataLayer,
    authorizers: [Ash.Policy.Authorizer],
    extensions: [AshPaperTrail.Resource]

  postgres do
    table "access_grants"
    repo Lex.Repo

    custom_indexes do
      index [:source_id, :user_id],
        unique: true,
        where: "revoked_at IS NULL AND source_id IS NOT NULL"

      index [:invitation_id], unique: true, where: "invitation_id IS NOT NULL"
    end

    check_constraints do
      check_constraint :source_id, "one_grant_target",
        check: "num_nonnulls(source_id, space_id) = 1"
    end
  end

  paper_trail do
    change_tracking_mode :full_diff
    store_action_name? true
    on_actions [:create, :update]
    ignore_attributes [:last_verified_at, :updated_at]
  end

  actions do
    defaults [:read, create: :*, update: :*]

    update :verify do
      accept [:last_verified_at]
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
    attribute :whitelisted_email_id, :uuid, source: :invitation_id, public?: true
    attribute :granted_by_user_id, :uuid, public?: true, allow_nil?: true
    attribute :granted_at, :utc_datetime_usec, public?: true, allow_nil?: false
    attribute :last_verified_at, :utc_datetime_usec, public?: true, allow_nil?: true
    attribute :revoked_at, :utc_datetime_usec, public?: true, allow_nil?: true
    attribute :revoked_by_user_id, :uuid, public?: true, allow_nil?: true
  end

  relationships do
    belongs_to :user, Lex.Accounts.User, attribute_public?: true, allow_nil?: false
    belongs_to :source, Lex.Access.Source, attribute_public?: true, allow_nil?: true
    belongs_to :space, Lex.Accounts.Space, attribute_public?: true, allow_nil?: true
    belongs_to :whitelisted_email, Lex.Access.WhitelistedEmail, define_attribute?: false

    belongs_to :external_identity, Lex.Accounts.ExternalIdentity,
      attribute_public?: true,
      allow_nil?: true
  end
end
