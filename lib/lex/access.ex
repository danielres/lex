defmodule Lex.Access do
  use Ash.Domain, otp_app: :lex, extensions: [AshPaperTrail.Domain]

  resources do
    resource Lex.Access.Source
    resource Lex.Access.SpaceSource
    resource Lex.Access.Invitation
    resource Lex.Access.Grant
    resource Lex.Access.Verification
    resource Lex.Access.Grant.Version
  end
end
