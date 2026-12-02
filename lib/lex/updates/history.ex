defmodule Lex.Updates.History do
  defmodule InvitationVisibility do
    use Ash.Policy.FilterCheck

    def describe(_options), do: "the update is public to the space or the viewer owns the space"

    def filter(_actor, _context, _options) do
      expr(version_action_name != :invite or version_source.space.owner_id == ^actor(:id))
    end
  end

  def version do
    quote do
      postgres do
        references do
          reference(:version_source, on_delete: :delete)
        end
      end
    end
  end

  def membership_version do
    cascade = version()

    quote do
      unquote(cascade)

      policies do
        policy action_type(:read) do
          authorize_if(Lex.Updates.History.InvitationVisibility)
        end
      end
    end
  end
end
