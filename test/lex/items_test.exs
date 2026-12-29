defmodule Lex.ItemsTest do
  use Lex.DataCase

  alias Lex.Accounts.Membership
  alias Lex.Items
  alias Lex.Items.Schema.Presets

  test "only owners can unlist and relist types within their space" do
    owner = create_scope()
    member = join_space(owner)
    other = create_scope("Other Space", owner.user)

    assert {:error, %Ash.Error.Forbidden{}} =
             Items.TypeVisibility.set("contact", false, scope: member)

    assert {:ok, hidden} = Items.TypeVisibility.set("contact", false, scope: owner)

    assert {:error, %Ash.Error.Forbidden{}} =
             Items.TypeVisibility.set("contact", true, scope: member)

    assert {:ok, %{"contact" => false}} = Items.TypeVisibility.by_key(member)
    assert Items.TypeVisibility.by_key(other) == {:ok, %{}}
    assert {:ok, listed} = Items.TypeVisibility.set("contact", true, scope: owner)
    assert listed.id == hidden.id
    assert {:ok, %{"contact" => true}} = Items.TypeVisibility.by_key(member)
  end

  test "unlisting blocks creation and conversion but preserves existing items" do
    scope = create_scope()
    schema = Presets.fetch("contact") |> Items.Schema.payload() |> Map.put("name", "Client")
    custom = Ash.create!(Items.Type, %{schema: schema}, scope: scope)
    {:ok, contact} = Items.create("contact", %{"title" => "Alice"}, scope)
    {:ok, client} = Items.create(custom.id, %{"title" => "Bob"}, scope)

    for {key, existing, source} <- [{"contact", contact, client}, {custom.id, client, contact}] do
      Items.TypeVisibility.set!(key, false, scope: scope)
      assert {:error, _} = Items.create(key, %{"title" => "New"}, scope)
      source = Ash.get!(Items.Item, source.id, scope: scope)
      assert {:error, _} = Ash.update(source, %{type_key: key}, scope: scope)
      assert {:ok, [_]} = Items.list_by_type(scope, key)
      assert {:ok, _} = Ash.update(existing, %{title: "Updated"}, scope: scope)
      Items.TypeVisibility.set!(key, true, scope: scope)
      assert {:ok, _} = Items.create(key, %{"title" => "New"}, scope)
    end
  end

  test "active members can read, and only shared content authors can write items" do
    owner = create_scope()
    member = join_space(owner)
    attrs = %{title: "Shared contact", preset_key: "contact"}
    item = Ash.create!(Items.Item, attrs, scope: owner)

    assert {:ok, [%Items.Item{id: id}]} = Items.list(member)
    assert id == item.id
    assert {:error, %Ash.Error.Forbidden{}} = Ash.create(Items.Item, attrs, scope: member)
    assert {:error, %Ash.Error.Forbidden{}} = Ash.update(item, %{title: "Edit"}, scope: member)
    assert {:error, %Ash.Error.Forbidden{}} = Ash.destroy(item, scope: member)

    assert {:ok, membership} =
             Membership.set_privileges(owner, member.membership, [:author_shared_content])

    assert {:ok, edited} = Ash.update(item, %{title: "Edited by a member"}, scope: member)
    assert {:ok, new_item} = Ash.create(Items.Item, attrs, scope: member)
    assert :ok = Ash.destroy(edited, scope: member)

    assert {:ok, _membership} = Membership.disable(owner, membership)
    assert {:ok, [_]} = Items.list(owner)
    assert {:ok, []} = Items.list(member)
    assert {:error, %Ash.Error.Forbidden{}} = Ash.destroy(new_item, scope: member)
  end

  test "authorship uses the creator's membership in the item's space and survives edits" do
    owner = create_scope()
    other_space = create_scope("Other Space", owner.user)
    member = join_space(owner)

    assert {:ok, _membership} =
             Membership.set_privileges(owner, member.membership, [:author_shared_content])

    attrs = %{title: "Shared contact", preset_key: "contact"}
    item = Ash.create!(Items.Item, attrs, scope: owner)
    other_item = Ash.create!(Items.Item, attrs, scope: other_space)

    assert other_item.author_id == other_space.membership.id
    assert {:ok, edited} = Ash.update(item, %{title: "Edited contact"}, scope: member)
    assert %Membership{} = author = Ash.load!(edited, :author, scope: member).author
    assert author.id == owner.membership.id

    assert {:error, %Ash.Error.Invalid{}} =
             Ash.create(Items.Item, Map.put(attrs, :author_id, member.membership.id),
               scope: owner
             )

    assert {:error, %Ash.Error.Invalid{}} =
             Ash.update(edited, %{author_id: member.membership.id}, scope: member)
  end

  test "lists and type keys respect the space and filter by preset or custom type" do
    scope = create_scope()
    other = create_scope("Other Space", scope.user)
    schema = Presets.fetch("contact") |> Items.Schema.payload() |> Map.put("name", "Client")
    type = Ash.create!(Items.Type, %{schema: schema}, scope: scope)
    {:ok, contact} = Items.create("contact", %{"title" => "Contact"}, scope)
    {:ok, client} = Items.create(type.id, %{"title" => "Client"}, scope)
    {:ok, _} = Items.create("contact", %{"title" => "Other"}, other)

    assert {:ok, [preset]} = Items.list_by_type(scope, "contact")
    assert preset.id == contact.id
    assert {:ok, [custom]} = Items.list_by_type(scope, type.id)
    assert custom.id == client.id
    assert {:ok, []} = Items.list_by_type(other, type.id)

    assert Items.type_keys_by_item_id(scope) ==
             {:ok, %{contact.id => "contact", client.id => type.id}}
  end

  test "type slugs are unique within a space, including presets" do
    scope = create_scope()
    other = create_scope("Other Space", scope.user)

    schema =
      Presets.fetch("contact") |> Items.Schema.payload() |> Map.put("name", "Médecin général")

    assert Items.Schema.slug(schema) == "médecin-général"
    type = Ash.create!(Items.Type, %{schema: schema}, scope: scope)
    assert {:ok, _} = Ash.update(type, %{schema: schema}, scope: scope)
    assert {:ok, _} = Ash.create(Items.Type, %{schema: schema}, scope: other)

    for name <- ["...", "CONTACT", "Médecin-Général"] do
      assert {:error, _} =
               Ash.create(Items.Type, %{schema: Map.put(schema, "name", name)}, scope: scope)
    end
  end

  test "a stale schema edit cannot overwrite a newer version" do
    scope = create_scope()
    schema = Presets.fetch("contact") |> Items.Schema.payload() |> Map.put("name", "Client")
    type = Ash.create!(Items.Type, %{schema: schema}, scope: scope)
    latest = Map.put(schema, "name", "Person")
    Ash.update!(type, %{schema: latest}, scope: scope)

    stale = Map.put(schema, "name", "Doctor")

    assert {:error, %Ash.Error.Invalid{errors: [%Ash.Error.Changes.StaleRecord{} | _]}} =
             Ash.update(type, %{schema: stale}, scope: scope)

    assert {:ok, %{schema: ^latest}} = Items.get_type(type.id, scope: scope)
  end

  test "items and custom types stay within their space even when both spaces have the same owner" do
    owner = create_scope()
    other_space = create_scope("Other Space", owner.user)
    type = create_client_type(owner)
    attrs = %{title: "Contact", item_type_id: type.id}
    item = Ash.create!(Items.Item, attrs, scope: owner)

    assert {:ok, []} = Items.list_types(other_space)
    assert {:ok, []} = Items.list(other_space)
    assert {:ok, nil} = Items.get_type(type.id, scope: other_space)
    assert {:ok, nil} = Ash.get(Items.Item, item.id, scope: other_space, not_found_error?: false)
    assert {:error, %Ash.Error.Invalid{}} = Ash.create(Items.Item, attrs, scope: other_space)
  end

  test "shared content authors can use custom types but only the space owner can manage them" do
    owner = create_scope()
    member = join_space(owner)

    assert {:ok, _membership} =
             Membership.set_privileges(owner, member.membership, [:author_shared_content])

    type = create_client_type(owner)
    schema = Map.put(type.schema, "name", "Other")
    assert {:ok, [%Items.Type{}]} = Items.list_types(member)

    assert {:ok, _item} =
             Ash.create(Items.Item, %{title: "Contact", item_type_id: type.id}, scope: member)

    assert {:error, %Ash.Error.Forbidden{}} =
             Ash.create(Items.Type, %{schema: schema}, scope: member)

    assert {:error, %Ash.Error.Forbidden{}} =
             Ash.update(type, %{schema: schema}, scope: member)
  end

  test "owning another space grants no write access to this space's items or types" do
    owner = create_scope()
    other_owner = create_scope("Other Space", create_user("Other Owner"))
    type = create_client_type(owner)
    item = Ash.create!(Items.Item, %{title: "Contact", item_type_id: type.id}, scope: owner)

    assert {:error, %Ash.Error.Forbidden{}} =
             Ash.update(item, %{title: "Other"}, scope: other_owner)

    assert {:error, %Ash.Error.Forbidden{}} = Ash.destroy(item, scope: other_owner)

    assert {:error, %Ash.Error.Forbidden{}} =
             Ash.update(type, %{schema: Map.put(type.schema, "name", "Other")},
               scope: other_owner
             )

    assert {:ok, %Items.Item{title: "Contact"}} = Ash.get(Items.Item, item.id, scope: owner)
  end

  test "writes validate fields and preserve omitted values after a schema edit" do
    scope = create_scope()
    schema = Presets.fetch("contact") |> Map.delete("id") |> Map.put("name", "Client")
    type = Ash.create!(Items.Type, %{schema: schema}, scope: scope)
    attrs = %{item_type_id: type.id, title: "Alice", fields: %{"phone" => "123"}}
    item = Ash.create!(Items.Item, attrs, scope: scope)

    schema =
      Map.update!(schema, "fields", &Enum.reject(&1, fn field -> field["key"] == "phone" end))

    Ash.update!(type, %{schema: schema}, scope: scope)

    assert {:ok, updated} =
             Ash.update(item, %{fields: %{"email" => "alice@example.com"}}, scope: scope)

    assert %{"phone" => "123", "email" => "alice@example.com"} = updated.fields

    assert {:error, %Ash.Error.Invalid{}} =
             Ash.update(updated, %{fields: %{"undeclared" => "x"}}, scope: scope)

    assert {:error, %Ash.Error.Invalid{}} =
             Ash.update(updated, %{fields: %{"email" => ["x"]}}, scope: scope)

    assert {:error, %Ash.Error.Invalid{}} =
             Ash.create(Items.Item, %{attrs | title: ""}, scope: scope)
  end

  test "conversion preserves the item and undeclared values across preset and custom types" do
    scope = create_scope()
    schema = Presets.fetch("contact") |> Items.Schema.payload()
    first = Ash.create!(Items.Type, %{schema: Map.put(schema, "name", "Person")}, scope: scope)
    second = Ash.create!(Items.Type, %{schema: Map.put(schema, "name", "Doctor")}, scope: scope)
    fields = %{"url" => "https://youtu.be/eQxrcCr6UAc", "channel" => "Channel"}

    video =
      Ash.create!(Items.Item, %{preset_key: "video", title: "Test", fields: fields}, scope: scope)

    contact = Ash.update!(video, %{type_key: first.id}, scope: scope)
    assert contact.item_type_id == first.id
    assert is_nil(contact.preset_key)
    assert is_nil(contact.provider)
    assert contact.fields["channel"] == "Channel"

    doctor =
      Ash.update!(contact, %{type_key: second.id, fields: %{"phone" => "123"}}, scope: scope)

    assert doctor.item_type_id == second.id
    restored = Ash.update!(doctor, %{type_key: "video"}, scope: scope)
    assert restored.id == video.id
    assert restored.author_id == video.author_id
    assert restored.preset_key == "video"
    assert is_nil(restored.item_type_id)
    assert restored.provider == "youtube"
    assert restored.fields["channel"] == "Channel"
    assert restored.fields["phone"] == "123"

    cleaned = Ash.update!(restored, %{remove_fields: ["phone"]}, scope: scope)
    refute Map.has_key?(cleaned.fields, "phone")
    assert {:error, _} = Ash.update(cleaned, %{remove_fields: ["url"]}, scope: scope)
  end

  test "conversion validates source-only edits and honors removals" do
    scope = create_scope()
    fields = %{"url" => "https://example.org", "channel" => "Old"}
    attrs = %{title: "Video", preset_key: "video", fields: fields}
    item = Ash.create!(Items.Item, attrs, scope: scope)

    for patch <- [%{"url" => "invalid"}, %{"unknown" => "extra"}] do
      assert {:error, _} = Ash.update(item, %{type_key: "contact", fields: patch}, scope: scope)
    end

    patch = %{"channel" => "New", "url" => "https://example.com"}
    changes = %{type_key: "contact", fields: patch, remove_fields: ["url"]}
    converted = Ash.update!(item, changes, scope: scope)
    assert converted.fields["channel"] == "New"
    refute Map.has_key?(converted.fields, "url")
  end

  test "conversion checks the destination, permissions and original item version" do
    scope = create_scope()
    member = join_space(scope)
    other = create_scope("Other Space", scope.user)
    schema = Presets.fetch("contact") |> Items.Schema.payload() |> Map.put("name", "Client")
    foreign = Ash.create!(Items.Type, %{schema: schema}, scope: other)
    item = Ash.create!(Items.Item, %{preset_key: "contact", title: "Test"}, scope: scope)
    assert {:error, _} = Ash.update(item, %{type_key: foreign.id}, scope: scope)
    assert {:error, _} = Ash.update(item, %{type_key: "video"}, scope: scope)

    attrs = %{type_key: "video", fields: %{"url" => "https://youtu.be/eQxrcCr6UAc"}}
    assert {:error, %Ash.Error.Forbidden{}} = Ash.update(item, attrs, scope: member)
    assert {:ok, _} = Ash.update(item, attrs, scope: scope)
    assert {:error, %Ash.Error.Invalid{}} = Ash.update(item, attrs, scope: scope)
  end

  test "changing a media URL preserves ordinary item fields" do
    scope = create_scope()

    item =
      Ash.create!(
        Items.Item,
        %{
          preset_key: "video",
          title: "Video",
          fields: %{"url" => "https://youtu.be/eQxrcCr6UAc", "channel" => "Channel"}
        },
        scope: scope
      )

    assert item.provider == "youtube"

    assert {:ok, updated} =
             Ash.update(item, %{fields: %{"url" => "https://youtu.be/aBcDeFgHiJk"}}, scope: scope)

    assert updated.provider == "youtube"
    assert updated.fields["channel"] == "Channel"
  end

  test "item changes are broadcast only within the owning space" do
    scope = create_scope()
    other_scope = create_scope("Other Space", scope.user)
    :ok = Items.subscribe(scope.space.id)

    other_item =
      Ash.create!(Items.Item, %{preset_key: "contact", title: "Other"}, scope: other_scope)

    item = Ash.create!(Items.Item, %{preset_key: "contact", title: "Local"}, scope: scope)
    other_id = other_item.id
    item_id = item.id

    assert_receive %Ash.Notifier.Notification{
      resource: Items.Item,
      data: %Items.Item{id: ^item_id}
    }

    refute_received %Ash.Notifier.Notification{
      resource: Items.Item,
      data: %Items.Item{id: ^other_id}
    }
  end

  defp create_client_type(owner) do
    schema = Presets.fetch("contact") |> Map.delete("id") |> Map.put("name", "Client")
    Ash.create!(Items.Type, %{schema: schema}, scope: owner)
  end

  defp join_space(owner) do
    user = create_user("Member")
    scope = grant_access(owner, user)
    {:ok, membership} = Membership.join(scope, user.dev_key)
    %{scope | membership: membership}
  end
end
