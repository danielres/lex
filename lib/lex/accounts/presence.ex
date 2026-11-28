defmodule Lex.Accounts.Presence do
  @moduledoc "The display and profile-link data for a membership viewing a space."

  alias Lex.Scope

  @enforce_keys [:space_id, :membership_id, :membership_slug, :display_name, :user_id, :hue]
  defstruct @enforce_keys

  def from_scope(%Scope{space: space, membership: membership, user: user}) do
    %__MODULE__{
      space_id: space.id,
      membership_id: membership.id,
      membership_slug: membership.slug,
      display_name: membership.display_name,
      user_id: user.id,
      hue: user.hue
    }
  end
end
