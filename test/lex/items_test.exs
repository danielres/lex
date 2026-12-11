defmodule Lex.ItemsTest do
  use Lex.DataCase

  alias Lex.Accounts.Membership
  alias Lex.Items
  alias Lex.Items.{Item, ItemType, Presets}

  test "active members can read, and only shared content authors can write items" do
    owner = create_scope()
    member = join_space(owner)
    attrs = %{title: "Shared contact", preset_key: "contact"}
    item = Ash.create!(Item, attrs, scope: owner)

    assert {:ok, [%Item{id: id}]} = Items.list(member)
    assert id == item.id
    assert {:error, %Ash.Error.Forbidden{}} = Ash.create(Item, attrs, scope: member)
    assert {:error, %Ash.Error.Forbidden{}} = Ash.update(item, %{title: "Edit"}, scope: member)
    assert {:error, %Ash.Error.Forbidden{}} = Ash.destroy(item, scope: member)

    assert {:ok, _membership} =
             Membership.set_privileges(owner, member.membership, [:author_shared_content])

    assert {:ok, edited} = Ash.update(item, %{title: "Edited by a member"}, scope: member)
    assert {:ok, _new_item} = Ash.create(Item, attrs, scope: member)
    assert :ok = Ash.destroy(edited, scope: member)

    assert {:ok, _membership} = Membership.disable(owner, member.membership)
    assert {:error, %Ash.Error.Forbidden{}} = Items.list(member)
  end

  test "authorship uses the creator's membership in the item's space and survives edits" do
    owner = create_scope()
    other_space = create_scope("Other Space", owner.user)
    member = join_space(owner)

    assert {:ok, _membership} =
             Membership.set_privileges(owner, member.membership, [:author_shared_content])

    attrs = %{title: "Shared contact", preset_key: "contact"}
    item = Ash.create!(Item, attrs, scope: owner)
    other_item = Ash.create!(Item, attrs, scope: other_space)

    assert other_item.author_id == other_space.membership.id
    assert {:ok, edited} = Ash.update(item, %{title: "Edited contact"}, scope: member)
    assert %Membership{} = author = Ash.load!(edited, :author, scope: member).author
    assert author.id == owner.membership.id

    assert {:error, %Ash.Error.Invalid{}} =
             Ash.create(Item, Map.put(attrs, :author_id, member.membership.id), scope: owner)

    assert {:error, %Ash.Error.Invalid{}} =
             Ash.update(edited, %{author_id: member.membership.id}, scope: member)
  end

  test "custom types are owner-managed and stay within their space" do
    owner = create_scope()
    member = join_space(owner)
    other_space = create_scope("Other Space", owner.user)

    assert {:ok, _membership} =
             Membership.set_privileges(owner, member.membership, [:author_shared_content])

    definition = Presets.fetch("contact") |> Map.delete("id")
    type = Ash.create!(ItemType, %{definition: definition}, scope: owner)
    attrs = %{title: "Contact", item_type_id: type.id}
    item = Ash.create!(Item, attrs, scope: member)

    assert {:ok, [%ItemType{}]} = Items.list_types(member)

    assert {:error, %Ash.Error.Forbidden{}} =
             Ash.create(ItemType, %{definition: definition}, scope: member)

    assert {:error, %Ash.Error.Forbidden{}} =
             Ash.update(type, %{definition: definition}, scope: member)

    assert {:ok, []} = Items.list_types(other_space)
    assert {:ok, []} = Items.list(other_space)
    assert {:error, _error} = Ash.create(Item, attrs, scope: other_space)
    assert {:error, _error} = Ash.update(item, %{title: "Other space"}, scope: other_space)
    assert {:error, _error} = Ash.destroy(item, scope: other_space)

    assert {:error, _error} =
             Ash.update(type, %{definition: Map.put(definition, "name", "Other")},
               scope: other_space
             )

    assert {:ok, %Item{title: "Contact"}} = Ash.get(Item, item.id, scope: owner)
  end

  test "writes validate fields and preserve omitted values after a schema edit" do
    scope = create_scope()
    definition = Presets.fetch("contact") |> Map.delete("id")
    type = Ash.create!(ItemType, %{definition: definition}, scope: scope)
    attrs = %{item_type_id: type.id, title: "Alice", fields: %{"phone" => "123"}}
    item = Ash.create!(Item, attrs, scope: scope)

    definition =
      Map.update!(definition, "fields", &Enum.reject(&1, fn field -> field["key"] == "phone" end))

    Ash.update!(type, %{definition: definition}, scope: scope)

    assert {:ok, updated} =
             Ash.update(item, %{fields: %{"email" => "alice@example.com"}}, scope: scope)

    assert %{"phone" => "123", "email" => "alice@example.com"} = updated.fields

    assert {:error, %Ash.Error.Invalid{}} =
             Ash.update(updated, %{fields: %{"undeclared" => "x"}}, scope: scope)

    assert {:error, %Ash.Error.Invalid{}} =
             Ash.update(updated, %{fields: %{"email" => ["x"]}}, scope: scope)

    assert {:error, %Ash.Error.Invalid{}} = Ash.create(Item, %{attrs | title: ""}, scope: scope)
  end

  test "changing a media URL drops metadata from the previous source" do
    scope = create_scope()

    item =
      Ash.create!(
        Item,
        %{
          preset_key: "video",
          title: "Video",
          fields: %{"url" => "https://youtu.be/eQxrcCr6UAc", "data_fetcher.channel" => "Channel"}
        },
        scope: scope
      )

    assert item.provider == "youtube"

    assert {:ok, updated} =
             Ash.update(item, %{fields: %{"url" => "https://youtu.be/aBcDeFgHiJk"}}, scope: scope)

    assert updated.provider == "youtube"
    refute Map.has_key?(updated.fields, "data_fetcher.channel")
  end

  test "item changes are broadcast only within the owning space" do
    scope = create_scope()
    other_scope = create_scope("Other Space", scope.user)
    :ok = Items.subscribe(scope.space.id)

    other_item = Ash.create!(Item, %{preset_key: "contact", title: "Other"}, scope: other_scope)
    item = Ash.create!(Item, %{preset_key: "contact", title: "Local"}, scope: scope)
    other_id = other_item.id
    item_id = item.id

    assert_receive %Ash.Notifier.Notification{resource: Item, data: %Item{id: ^item_id}}
    refute_received %Ash.Notifier.Notification{resource: Item, data: %Item{id: ^other_id}}
  end

  defp join_space(owner) do
    user = create_user("Member")
    {:ok, invitation} = Membership.invite(owner, user.id)
    scope = %{owner | user: user, membership: invitation}
    {:ok, membership} = Membership.accept(scope, invitation, user.display_name)
    %{scope | membership: membership}
  end
end
