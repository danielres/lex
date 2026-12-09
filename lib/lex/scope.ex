defmodule Lex.Scope do
  alias Lex.Accounts.Membership
  alias Lex.Accounts.Space

  @enforce_keys [:user]
  defstruct [:membership, :space, :user]

  def active_member?(%__MODULE__{
        user: %{id: user_id},
        membership: %{
          __struct__: Membership,
          status: :active,
          user_id: user_id,
          space_id: space_id
        },
        space: %{__struct__: Space, id: space_id}
      }),
      do: true

  def active_member?(%__MODULE__{}), do: false

  def space_owner?(%__MODULE__{user: %{id: id}, space: %{owner_id: id}}) when not is_nil(id),
    do: true

  def space_owner?(%__MODULE__{}), do: false

  defimpl Ash.Scope.ToOpts do
    def get_actor(%{user: user}), do: {:ok, user}
    def get_authorize?(_scope), do: :error
    def get_context(_scope), do: :error
    def get_tenant(%{space: nil}), do: :error
    def get_tenant(%{space: %{id: space_id}}), do: {:ok, space_id}
    def get_tracer(_scope), do: :error
  end
end
