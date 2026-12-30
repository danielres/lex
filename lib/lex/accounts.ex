defmodule Lex.Accounts do
  use Ash.Domain,
    otp_app: :lex,
    extensions: [AshPaperTrail.Domain, AshAdmin.Domain, AshPhoenix]

  admin do
    show? true
  end

  resources do
    resource Lex.Accounts.FormerMember
    resource Lex.Accounts.Membership
    resource Lex.Accounts.Membership.Version
    resource Lex.Accounts.Space
    resource Lex.Accounts.Token
    resource Lex.Accounts.User
    resource Lex.Accounts.ExternalIdentity
  end
end
