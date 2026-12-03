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
      relationships do
        belongs_to :actor_membership, Lex.Accounts.Membership
      end

      changes do
        change {Lex.Changes.RelateActorMembership, attribute: :actor_membership_id}, on: [:create]
      end

      postgres do
        custom_indexes do
          index([:space_id, :version_inserted_at, :id])
        end

        references do
          reference(:version_source, on_delete: :delete)
          reference(:actor_membership, on_delete: :nilify)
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
