defmodule Lex.Access.Telegram.BotTest do
  use Lex.DataCase

  alias Lex.Access
  alias Lex.Access.Telegram
  alias Lex.Accounts.Identities
  alias Lex.Accounts.Membership

  setup do
    previous = Application.fetch_env(:lex, :telegram_provider)
    Application.put_env(:lex, :telegram_provider, __MODULE__)

    on_exit(fn ->
      case previous do
        {:ok, provider} -> Application.put_env(:lex, :telegram_provider, provider)
        :error -> Application.delete_env(:lex, :telegram_provider)
      end
    end)
  end

  def check("-11", "777"), do: :creator
  def check("-11", "123"), do: :member
  def check("-11", "456"), do: :unknown

  test "the bot's role follows the latest Telegram update" do
    change_role(1, "member")
    assert_role(:member, true)

    change_role(2, "administrator")
    assert_role(:administrator, true)

    change_role(3, "left")
    change_role(3, "administrator")
    change_role(2, "administrator")
    assert_role(:unavailable, false)
  end

  test "newer bot and member events survive a restart in Telegram numbering" do
    owner = create_scope()
    telegram_group("-11", [owner])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 1)

    member_update(100, "member")
    assert Access.eligible?(user.id, owner.space.id)
    change_role(101, "left")

    later = 700_000
    change_role(2, "administrator", later)
    change_role(102, "left")
    assert_role(:administrator, true)

    member_update(103, "member")
    refute Access.eligible?(user.id, owner.space.id)
    member_update(3, "member", later)
    assert Access.eligible?(user.id, owner.space.id)
    member_update(1, "left", later + 700_000)
    member_update(1, "member", later + 700_000)
    member_update(4, "member", later)
    refute Access.eligible?(user.id, owner.space.id)
  end

  test "only the group creator can discover and connect a member bot" do
    owner = create_scope()
    other = create_scope("Other", create_user("Other"))
    {:ok, _} = Identities.resolve(:telegram, %{"sub" => 777}, owner.user, 1)
    {:ok, _} = Identities.resolve(:telegram, %{"sub" => 123}, other.user, 1)
    change_role(1, "member")

    assert %{groups: [%{id: id}]} = Telegram.Groups.discover(owner, [])
    assert %{groups: []} = Telegram.Groups.discover(other, [])
    assert {:error, :forbidden} = Telegram.Groups.connect(other, id)
    assert :ok = Telegram.Groups.connect(owner, id)
    assert :ok = Telegram.Sync.run_due()
    assert Access.eligible?(other.user.id, owner.space.id)
  end

  test "failed ownership checks hide the group and prevent connection" do
    owner = create_scope()
    {:ok, _} = Identities.resolve(:telegram, %{"sub" => 456}, owner.user, 1)
    change_role(1, "member")
    [source] = Ash.read!(Access.Source, authorize?: false)

    assert %{groups: [], incomplete?: true} = Telegram.Groups.discover(owner, [])
    assert {:error, :ownership_unverified} = Telegram.Groups.connect(owner, source.id)
    assert [] == Telegram.Groups.connections(owner)
  end

  test "promotion and demotion keep grants, removal requires fresh checks across spaces" do
    owner = create_scope()
    other = create_scope("Other", owner.user)
    source = telegram_group("-11", [owner, other])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 1)
    identity = Telegram.Sync.identity(user.id)
    :ok = Telegram.Sync.observe(source, identity, {1, 1}, :member)
    [grant] = Ash.read!(Access.Grant, authorize?: false)

    for {id, role} <- [{2, "member"}, {3, "administrator"}] do
      change_role(id, role)
      assert Access.eligible?(user.id, owner.space.id)
      assert Access.eligible?(user.id, other.space.id)

      assert Ash.get!(Access.Grant, grant.id, authorize?: false).last_verified_at ==
               grant.last_verified_at
    end

    change_role(5, "kicked")
    refute Access.eligible?(user.id, owner.space.id)
    refute Access.eligible?(user.id, other.space.id)

    change_role(6, "member")
    member_update(4, "member")
    :ok = Telegram.Sync.observe(source, identity, {1, 5}, :member)
    refute Access.eligible?(user.id, owner.space.id)
    refute Access.eligible?(user.id, other.space.id)

    assert :ok = Telegram.Sync.run_due()
    assert Access.eligible?(user.id, owner.space.id)
    assert Access.eligible?(user.id, other.space.id)
  end

  test "a returning bot cannot undo a disconnection or a disabled membership" do
    owner = create_scope()
    other = create_scope("Other", owner.user)
    source = telegram_group("-11", [owner, other])
    {:ok, user} = Identities.resolve(:telegram, %{"sub" => 123}, nil, 1)
    scope = %Lex.Scope{space: owner.space, user: user}
    member_update(1, "member")
    {:ok, membership} = Membership.join(scope, "Ada")
    {:ok, _} = Membership.disable(owner, membership)
    :ok = Telegram.Groups.disconnect(other, source.id)

    change_role(2, "left")
    change_role(3, "administrator")
    :ok = Telegram.Sync.run_due()
    assert Access.eligible?(user.id, owner.space.id)
    assert :denied = Access.entry(scope)
    refute Access.eligible?(user.id, other.space.id)
  end

  defp member_update(id, status, date \\ 1) do
    assert :ok =
             Telegram.Bot.receive_update(%{
               "update_id" => id,
               "chat_member" => %{
                 "date" => date,
                 "chat" => %{"id" => -11},
                 "new_chat_member" => %{"user" => %{"id" => 123}, "status" => status}
               }
             })
  end

  defp change_role(id, status, date \\ 1) do
    assert :ok =
             Telegram.Bot.receive_update(%{
               "update_id" => id,
               "my_chat_member" => %{
                 "date" => date,
                 "chat" => %{"id" => -11, "title" => "Hikers", "type" => "group"},
                 "new_chat_member" => %{"status" => status}
               }
             })
  end

  defp assert_role(role, available?) do
    source =
      Ash.get!(Access.Source, [provider: :telegram, subject: "-11"],
        load: [:available],
        authorize?: false
      )

    assert source.bot_role == role
    assert source.available == available?
    assert Access.Source.available?(source) == available?
  end
end
