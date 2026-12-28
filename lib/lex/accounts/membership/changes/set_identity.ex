defmodule Lex.Accounts.Membership.Changes.SetIdentity do
  use Ash.Resource.Change

  alias Utils.Slugify

  @impl true
  def change(changeset, _options, _context) do
    case Ash.Changeset.get_argument(changeset, :display_name) do
      nil -> changeset
      name -> set_identity(changeset, name)
    end
  end

  defp set_identity(changeset, display_name) do
    display_name = display_name |> String.split() |> Enum.join(" ")
    slug = Slugify.generate(display_name)

    if slug == "" do
      Ash.Changeset.add_error(changeset,
        field: :display_name,
        message: "must contain at least one letter or number"
      )
    else
      changeset
      |> Ash.Changeset.force_change_attribute(:display_name, display_name)
      |> Ash.Changeset.force_change_attribute(:slug, slug)
    end
  end
end
