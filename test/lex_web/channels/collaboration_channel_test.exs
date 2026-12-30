defmodule LexWeb.CollaborationChannelTest do
  use Lex.DataCase

  import Phoenix.ChannelTest

  require Ash.Query

  alias Lex.Accounts.Membership
  alias Lex.Collaboration
  alias Lex.Collaboration.Contributors
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageDocument
  alias Lex.Wiki.PageRevision
  alias Yex.Sync
  alias Yex.Sync.SharedDoc

  @endpoint LexWeb.Endpoint

  setup do
    {:ok, scope: create_scope()}
  end

  test "clients in one room share a document without leaking updates to another room", %{
    scope: scope
  } do
    room = unique_room(scope)
    other_room = unique_room(scope)

    first_socket = scope |> join_channel(room)
    second_socket = scope |> join_channel(room)
    other_socket = scope |> join_channel(other_room)

    assert {:ok, shared_doc} = scope |> Collaboration.open_document(room)
    assert {:ok, ^shared_doc} = scope |> Collaboration.open_document(room)
    assert {:ok, other_shared_doc} = scope |> Collaboration.open_document(other_room)
    refute shared_doc == other_shared_doc

    push(first_socket, "yjs_sync", {:binary, sync_step1_message()})
    assert_push "yjs", {:binary, sync_reply}
    assert {:ok, {:sync, {:sync_step2, _update}}} = Sync.message_decode(sync_reply)
    assert_push "yjs", {:binary, server_sync_step1}
    assert {:ok, {:sync, {:sync_step1, _state_vector}}} = Sync.message_decode(server_sync_step1)
    assert_push "yjs", {:binary, awareness_reply}
    assert {:ok, {:awareness, _awareness}} = Sync.message_decode(awareness_reply)

    update_message = document_update_message("shared text")
    push(first_socket, "yjs", {:binary, update_message})

    assert_push "yjs", {:binary, received_message}
    assert Sync.message_decode(received_message) == Sync.message_decode(update_message)
    refute_push "yjs", _message, 50

    push(second_socket, "yjs_sync", {:binary, sync_step1_message()})
    assert_push "yjs", {:binary, second_sync_reply}

    assert {:ok, {:sync, {:sync_step2, update}}} =
             Sync.message_decode(second_sync_reply)

    synced_doc = Yex.Doc.new()
    assert :ok = Yex.apply_update(synced_doc, update)
    assert Yex.Doc.get_text(synced_doc, "content") |> Yex.Text.to_string() == "shared text"

    shared_doc_monitor = Process.monitor(shared_doc)
    other_shared_doc_monitor = Process.monitor(other_shared_doc)
    close_channel(first_socket)
    close_channel(second_socket)
    close_channel(other_socket)
    assert_receive {:DOWN, ^shared_doc_monitor, :process, ^shared_doc, :normal}
    assert_receive {:DOWN, ^other_shared_doc_monitor, :process, ^other_shared_doc, :normal}
  end

  test "a document exits only after its final observing channel closes", %{scope: scope} do
    room = unique_room(scope)
    first_socket = scope |> join_channel(room)
    second_socket = scope |> join_channel(room)
    {:ok, shared_doc} = scope |> Collaboration.open_document(room)
    monitor = Process.monitor(shared_doc)

    push(first_socket, "yjs", {:binary, document_update_message("persisted text")})
    close_channel(first_socket)
    assert Process.alive?(shared_doc)
    assert {:ok, ^shared_doc} = scope |> Collaboration.open_document(room)
    assert persisted_document_count(scope, room) == 0

    close_channel(second_socket)
    assert_receive {:DOWN, ^monitor, :process, ^shared_doc, :normal}
    assert_eventually(fn -> Registry.lookup(Lex.Collaboration.Registry, room) == [] end)
    assert persisted_document_count(scope, room) == 1
    assert scope |> persisted_text(room) == "persisted text"
    assert Ash.read!(PageRevision, scope: scope) == []
  end

  test "persisted state hydrates the document when its room reopens", %{scope: scope} do
    room = unique_room(scope)
    socket = scope |> join_channel(room)
    {:ok, shared_doc} = scope |> Collaboration.open_document(room)
    monitor = Process.monitor(shared_doc)

    push(socket, "yjs", {:binary, document_update_message("persistent text")})
    close_channel(socket)
    assert_receive {:DOWN, ^monitor, :process, ^shared_doc, :normal}

    reopened_socket = scope |> join_channel(room)
    push(reopened_socket, "yjs_sync", {:binary, sync_step1_message()})
    assert_push "yjs", {:binary, sync_reply}
    assert {:ok, {:sync, {:sync_step2, update}}} = Sync.message_decode(sync_reply)

    synced_doc = Yex.Doc.new()
    assert :ok = Yex.apply_update(synced_doc, update)
    assert Yex.Doc.get_text(synced_doc, "content") |> Yex.Text.to_string() == "persistent text"

    {:ok, reopened_shared_doc} = scope |> Collaboration.open_document(room)
    reopened_monitor = Process.monitor(reopened_shared_doc)
    close_channel(reopened_socket)
    assert_receive {:DOWN, ^reopened_monitor, :process, ^reopened_shared_doc, :normal}
  end

  test "room persistence does not depend on the member who opened it", %{scope: scope} do
    page = scope |> Page.ensure!(unique_slug())
    room = "#{page.id}/main"
    editor = create_user("Initial Editor")
    editor_scope = scope |> member_scope(editor, "Initial Editor")
    {:ok, shared_doc} = editor_scope |> Collaboration.open_document(room)
    :ok = SharedDoc.observe(shared_doc)

    :ok =
      SharedDoc.update_doc(shared_doc, fn doc ->
        doc |> Yex.Doc.get_text("content") |> Yex.Text.insert(0, "survives revocation")
      end)

    {:ok, _membership} = scope |> Membership.disable(editor_scope.membership)

    monitor = Process.monitor(shared_doc)
    :ok = Collaboration.close_document(shared_doc)
    assert_receive {:DOWN, ^monitor, :process, ^shared_doc, :normal}

    assert scope |> persisted_text(room) == "survives revocation"
  end

  test "nested documents persist independently", %{scope: scope} do
    page = scope |> Page.ensure!(unique_slug())
    main_room = "#{page.id}/main"
    caption_room = "#{page.id}/caption-1"
    main_socket = scope |> join_channel(main_room)
    caption_socket = scope |> join_channel(caption_room)
    {:ok, main_shared_doc} = scope |> Collaboration.open_document(main_room)
    {:ok, caption_shared_doc} = scope |> Collaboration.open_document(caption_room)
    main_monitor = Process.monitor(main_shared_doc)
    caption_monitor = Process.monitor(caption_shared_doc)

    push(main_socket, "yjs", {:binary, document_update_message("main text")})
    push(caption_socket, "yjs", {:binary, document_update_message("caption text")})
    close_channel(main_socket)
    close_channel(caption_socket)
    assert_receive {:DOWN, ^main_monitor, :process, ^main_shared_doc, :normal}
    assert_receive {:DOWN, ^caption_monitor, :process, ^caption_shared_doc, :normal}

    assert scope |> persisted_text(main_room) == "main text"
    assert scope |> persisted_text(caption_room) == "caption text"
  end

  test "saving records changed active documents and skips unchanged ones", %{
    scope: scope
  } do
    page = scope |> Page.ensure!(unique_slug())
    main_room = "#{page.id}/main"
    caption_room = "#{page.id}/caption-1"
    {:ok, main_shared_doc} = scope |> Collaboration.open_document(main_room)
    {:ok, caption_shared_doc} = scope |> Collaboration.open_document(caption_room)
    :ok = SharedDoc.observe(main_shared_doc)
    :ok = SharedDoc.observe(caption_shared_doc)

    :ok =
      SharedDoc.update_doc(main_shared_doc, fn doc ->
        doc |> Yex.Doc.get_text("content") |> Yex.Text.insert(0, "main")
      end)

    :ok =
      SharedDoc.update_doc(caption_shared_doc, fn doc ->
        doc |> Yex.Doc.get_text("content") |> Yex.Text.insert(0, "caption")
      end)

    documents = [
      document_snapshot("main", "Main"),
      document_snapshot("caption-1", "Caption")
    ]

    assert :ok =
             scope |> Collaboration.save(page, documents)

    assert :ok =
             scope |> Collaboration.save(page, documents)

    page_documents =
      PageDocument
      |> Ash.Query.sort(:document_key)
      |> Ash.read!(scope: scope)

    assert Enum.map(page_documents, & &1.document_key) == ["caption-1", "main"]
    assert Enum.map(page_documents, & &1.search_text) == ["Caption", "Main"]

    assert [revision] = Ash.read!(PageRevision, scope: scope)
    assert revision.lexical_state == document_snapshot("main", "Main")["lexical_state"]
    assert revision.search_text == "Caption\nMain"

    main_monitor = Process.monitor(main_shared_doc)
    caption_monitor = Process.monitor(caption_shared_doc)
    :ok = Collaboration.close_document(main_shared_doc)
    :ok = Collaboration.close_document(caption_shared_doc)
    assert_receive {:DOWN, ^main_monitor, :process, ^main_shared_doc, :normal}
    assert_receive {:DOWN, ^caption_monitor, :process, ^caption_shared_doc, :normal}
  end

  test "update confirmation acknowledges preceding document updates", %{scope: scope} do
    room = unique_room(scope)
    socket = scope |> join_channel(room)

    push(socket, "yjs", {:binary, document_update_message("before confirmation")})
    reference = push(socket, "confirm_updates_applied", %{})
    assert_reply reference, :ok, %{}

    assert {:ok, shared_doc} = scope |> Collaboration.open_document(room)
    doc = SharedDoc.get_doc(shared_doc)
    assert doc |> Yex.Doc.get_text("content") |> Yex.Text.to_string() == "before confirmation"

    monitor = Process.monitor(shared_doc)
    close_channel(socket)
    assert_receive {:DOWN, ^monitor, :process, ^shared_doc, :normal}
  end

  test "saving requires active document rooms", %{scope: scope} do
    page = scope |> Page.ensure!(unique_slug())

    assert {:error, {:document_save_failed, "main", :document_not_open}} =
             scope
             |> Collaboration.save(page, [document_snapshot("main", "Missing")])
  end

  test "awareness is not included in the persisted document", %{scope: scope} do
    room = unique_room(scope)
    socket = scope |> join_channel(room)
    {:ok, shared_doc} = scope |> Collaboration.open_document(room)
    monitor = Process.monitor(shared_doc)
    doc = Yex.Doc.new()
    {:ok, awareness} = Yex.Awareness.new(doc)
    :ok = Yex.Awareness.set_local_state(awareness, %{"name" => "Guest"})
    {:ok, awareness_update} = Yex.Awareness.encode_update(awareness)
    awareness_message = Sync.message_encode!({:awareness, awareness_update})

    push(socket, "yjs", {:binary, awareness_message})
    close_channel(socket)
    assert_receive {:DOWN, ^monitor, :process, ^shared_doc, :normal}

    assert scope |> persisted_text(room) == ""
  end

  test "read-only members can synchronize awareness but cannot update documents", %{scope: scope} do
    page = scope |> Page.ensure!(unique_slug())
    room = "#{page.id}/main"
    read_only_scope = scope |> read_only_member_scope()
    socket = read_only_scope |> join_channel(room)
    observer_socket = read_only_scope |> join_channel(room)
    {:ok, shared_doc} = read_only_scope |> Collaboration.open_document(room)

    push(socket, "yjs_sync", {:binary, sync_step1_message()})
    assert_push "yjs", {:binary, sync_reply}
    assert {:ok, {:sync, {:sync_step2, _update}}} = Sync.message_decode(sync_reply)
    assert_push "yjs", {:binary, server_sync_step1}
    assert {:ok, {:sync, {:sync_step1, _state_vector}}} = Sync.message_decode(server_sync_step1)
    assert_push "yjs", {:binary, awareness_reply}
    assert {:ok, {:awareness, _awareness}} = Sync.message_decode(awareness_reply)

    doc = Yex.Doc.new()
    {:ok, awareness} = Yex.Awareness.new(doc)
    :ok = Yex.Awareness.set_local_state(awareness, %{"name" => "Reader"})
    {:ok, awareness_update} = Yex.Awareness.encode_update(awareness)
    awareness_message = Sync.message_encode!({:awareness, awareness_update})

    push(socket, "yjs", {:binary, awareness_message})
    assert_push "yjs", {:binary, received_awareness}
    assert Sync.message_decode(received_awareness) == Sync.message_decode(awareness_message)

    reference = push(socket, "yjs", {:binary, document_update_message("forbidden")})
    assert_reply reference, :error, %{reason: "editing not permitted"}

    text =
      shared_doc
      |> SharedDoc.get_doc()
      |> Yex.Doc.get_text("content")
      |> Yex.Text.to_string()

    assert text == ""

    monitor = Process.monitor(shared_doc)
    close_channel(socket)
    close_channel(observer_socket)
    assert_receive {:DOWN, ^monitor, :process, ^shared_doc, :normal}
  end

  test "revoking edit privileges affects an existing channel", %{scope: scope} do
    page = scope |> Page.ensure!(unique_slug())
    room = "#{page.id}/main"
    editor = create_user("Editor")
    editor_scope = scope |> member_scope(editor, "Editor") |> grant_page_editing(scope)
    socket = editor_scope |> join_channel(room)

    {:ok, _membership} = scope |> Membership.set_privileges(editor_scope.membership, [])

    reference = push(socket, "yjs", {:binary, document_update_message("forbidden")})
    assert_reply reference, :error, %{reason: "editing not permitted"}

    close_channel(socket)
  end

  test "losing the final grant closes the channel without disabling the member", %{scope: owner} do
    group = telegram_group("Hikers", [owner])
    {:ok, user} = Lex.Accounts.Identities.resolve(:telegram, %{"sub" => 123}, nil, 1)
    identity = Lex.Access.Telegram.Sync.identity(user.id)
    :ok = Lex.Access.Telegram.Sync.observe(group, identity, {1, 1}, :member)
    scope = %Lex.Scope{space: owner.space, user: user}
    {:ok, member} = Membership.join(scope, "Reader")
    socket = join_channel(%{scope | membership: member}, unique_room(owner))
    pid = socket.channel_pid
    Process.unlink(pid)
    monitor = Process.monitor(pid)

    :ok = Lex.Access.Telegram.Sync.observe(group, identity, {1, 2}, :absent)
    assert_receive {:DOWN, ^monitor, :process, ^pid, :normal}, 1000
    assert {:ok, %{status: :active}} = Membership.get(owner, member.id)
  end

  test "disabling a member stops their existing channel", %{scope: scope} do
    page = scope |> Page.ensure!(unique_slug())
    room = "#{page.id}/main"
    editor = create_user("Editor")
    editor_scope = scope |> member_scope(editor, "Editor")
    socket = editor_scope |> join_channel(room)
    channel_pid = socket.channel_pid
    Process.unlink(channel_pid)
    monitor = Process.monitor(channel_pid)

    {:ok, _membership} = scope |> Membership.disable(editor_scope.membership)

    assert_receive {:DOWN, ^monitor, :process, ^channel_pid, :normal}
  end

  test "membership lookup errors pause and resynchronize an existing channel", %{scope: scope} do
    page = scope |> Page.ensure!(unique_slug())
    room = "#{page.id}/main"
    editor = create_user("Editor")
    editor_scope = scope |> member_scope(editor, "Editor") |> grant_page_editing(scope)
    socket = editor_scope |> join_channel(room)
    channel_pid = socket.channel_pid
    {:ok, shared_doc} = editor_scope |> Collaboration.open_document(room)
    monitor = Process.monitor(shared_doc)
    invalid_tenant = %{editor_scope | space: %{editor_scope.space | id: "invalid-tenant"}}

    assert {:error, _error} = Membership.get(invalid_tenant)
    replace_channel_scope(socket, invalid_tenant)

    sync_reference = push(socket, "yjs_sync", {:binary, sync_step1_message()})
    update_reference = push(socket, "yjs", {:binary, document_update_message("blocked")})
    confirmation_reference = push(socket, "confirm_updates_applied", %{})

    assert_reply sync_reference, :error, %{reason: "membership verification unavailable"}
    assert_reply update_reference, :error, %{reason: "membership verification unavailable"}

    assert_reply confirmation_reference, :error, %{
      reason: "membership verification unavailable"
    }

    channel_socket = Phoenix.Channel.Server.socket(channel_pid)
    retry_timer = channel_socket.assigns.membership_retry_timer
    assert is_reference(retry_timer)
    assert channel_socket.assigns.membership_status == :unavailable

    second_reference = push(socket, "confirm_updates_applied", %{})
    assert_reply second_reference, :error, %{reason: "membership verification unavailable"}

    channel_socket = Phoenix.Channel.Server.socket(channel_pid)
    assert channel_socket.assigns.membership_retry_timer == retry_timer

    send(channel_pid, {:yjs, document_update_message("not forwarded"), shared_doc})
    refute_push "yjs", _message, 50
    refute_receive {:DOWN, ^monitor, :process, ^shared_doc, _reason}

    replace_channel_scope(socket, editor_scope)
    send(channel_pid, :retry_membership)

    assert_push "yjs_resync", %{}

    channel_socket = Phoenix.Channel.Server.socket(channel_pid)
    assert channel_socket.assigns.membership_retry_timer == nil
    assert channel_socket.assigns.membership_status == :active

    send(channel_pid, {:yjs, document_update_message("forwarded"), shared_doc})
    assert_push "yjs", {:binary, _message}

    push(socket, "yjs", {:binary, document_update_message("recovered")})
    confirmation_reference = push(socket, "confirm_updates_applied", %{})
    assert_reply confirmation_reference, :ok, %{}

    text =
      shared_doc
      |> SharedDoc.get_doc()
      |> Yex.Doc.get_text("content")
      |> Yex.Text.to_string()

    assert text == "recovered"

    close_channel(socket)
    assert_receive {:DOWN, ^monitor, :process, ^shared_doc, :normal}
  end

  test "a revision attributes document updates without counting awareness", %{scope: scope} do
    page = scope |> Page.ensure!(unique_slug())
    main_room = "#{page.id}/main"
    caption_room = "#{page.id}/caption-1"
    main_editor = create_user("Main Editor")
    caption_editor = create_user("Caption Editor")

    main_editor_scope =
      scope |> member_scope(main_editor, "Main Editor") |> grant_page_editing(scope)

    caption_editor_scope =
      scope |> member_scope(caption_editor, "Caption Editor") |> grant_page_editing(scope)

    saver_socket = scope |> join_channel(main_room)
    main_socket = main_editor_scope |> join_channel(main_room)
    caption_socket = caption_editor_scope |> join_channel(caption_room)

    awareness_doc = Yex.Doc.new()
    {:ok, awareness} = Yex.Awareness.new(awareness_doc)
    :ok = Yex.Awareness.set_local_state(awareness, %{"name" => "Saver"})
    {:ok, awareness_update} = Yex.Awareness.encode_update(awareness)
    awareness_message = Sync.message_encode!({:awareness, awareness_update})

    push(saver_socket, "yjs", {:binary, awareness_message})
    push(main_socket, "yjs", {:binary, document_update_message("main")})
    push(caption_socket, "yjs", {:binary, document_update_message("caption")})

    saver_reference = push(saver_socket, "confirm_updates_applied", %{})
    main_reference = push(main_socket, "confirm_updates_applied", %{})
    caption_reference = push(caption_socket, "confirm_updates_applied", %{})

    assert_reply saver_reference, :ok, %{}
    assert_reply main_reference, :ok, %{}
    assert_reply caption_reference, :ok, %{}

    documents = [
      document_snapshot("main", "Main"),
      document_snapshot("caption-1", "Caption")
    ]

    assert :ok = scope |> Collaboration.save(page, documents)

    [revision] = scope |> PageRevision.list!(page)
    contributor_membership_ids = Enum.map(revision.contributors, & &1.id)

    assert revision.saved_by_membership.id == scope.membership.id

    assert Enum.sort(contributor_membership_ids) ==
             Enum.sort([main_editor_scope.membership.id, caption_editor_scope.membership.id])

    assert Contributors.capture([main_room, caption_room]).contributor_membership_ids == []

    :ok = Contributors.record(main_room, main_editor_scope.membership.id)

    assert :ok =
             scope |> Collaboration.save(page, documents)

    assert Contributors.capture([main_room]).contributor_membership_ids == []

    close_channel(saver_socket)
    close_channel(main_socket)
    close_channel(caption_socket)
  end

  test "invalid and nonexistent page rooms cannot join", %{scope: scope} do
    assert {:error, %{reason: ":invalid_room"}} = scope |> join_error("")
    assert {:error, %{reason: ":invalid_room"}} = scope |> join_error("not-a-page/main")

    page = scope |> Page.ensure!(unique_slug())
    assert {:error, %{reason: ":invalid_room"}} = scope |> join_error("#{page.id}/")

    document_key = String.duplicate("x", 256)

    assert {:error, %{reason: ":invalid_room"}} =
             scope |> join_error("#{page.id}/#{document_key}")

    missing_page_id = Ash.UUIDv7.generate()

    assert {:error, %{reason: ":page_not_found"}} =
             scope |> join_error("#{missing_page_id}/main")
  end

  test "corrupt persisted state prevents the room from opening", %{scope: scope} do
    page = scope |> Page.ensure!(unique_slug())

    PageDocument
    |> Ash.Changeset.for_create(
      :persist,
      %{
        page_id: page.id,
        document_key: "main",
        yjs_state: <<255>>
      },
      scope: scope
    )
    |> Ash.create!(authorize?: false)

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert {:error, %{reason: ":document_unavailable"}} =
                 scope |> join_error("#{page.id}/main")
      end)

    assert log =~ "could not restore Yjs document"
  end

  defp close_channel(socket) do
    Process.unlink(socket.channel_pid)
    :ok = close(socket)
  end

  defp replace_channel_scope(socket, scope) do
    :sys.replace_state(socket.channel_pid, fn channel_socket ->
      assigns = channel_socket.assigns |> Map.put(:scope, scope)
      %{channel_socket | assigns: assigns}
    end)

    :ok
  end

  defp document_update_message(text) do
    doc = Yex.Doc.new()
    doc |> Yex.Doc.get_text("content") |> Yex.Text.insert(0, text)
    {:ok, update} = Yex.encode_state_as_update(doc)
    Sync.message_encode!({:sync, {:sync_update, update}})
  end

  defp document_snapshot(document_key, text) do
    %{
      "document_key" => document_key,
      "lexical_state" => %{
        "root" => %{
          "children" => [],
          "text" => text,
          "type" => "root",
          "version" => 1
        }
      },
      "search_text" => text
    }
  end

  defp join_channel(scope, room) do
    LexWeb.CollaborationSocket
    |> socket(nil, %{scope: scope})
    |> subscribe_and_join!(LexWeb.CollaborationChannel, "y_doc:#{room}")
  end

  defp join_error(scope, room) do
    LexWeb.CollaborationSocket
    |> socket(nil, %{scope: scope})
    |> subscribe_and_join(LexWeb.CollaborationChannel, "y_doc:#{room}")
  end

  defp read_only_member_scope(scope) do
    member = create_user("Reader")
    member_scope = scope |> member_scope(member, "Reader")
    {:ok, membership} = scope |> Membership.set_privileges(member_scope.membership, [])

    %{member_scope | membership: membership}
  end

  defp grant_page_editing(member_scope, owner_scope) do
    {:ok, membership} =
      owner_scope |> Membership.set_privileges(member_scope.membership, [:author_shared_content])

    %{member_scope | membership: membership}
  end

  defp member_scope(scope, user, display_name) do
    member_scope = scope |> grant_access(user)
    {:ok, membership} = member_scope |> Membership.join(display_name)

    %{member_scope | membership: membership}
  end

  defp sync_step1_message do
    doc = Yex.Doc.new()
    {:ok, step1} = Sync.get_sync_step1(doc)
    Sync.message_encode!({:sync, step1})
  end

  defp unique_room(scope) do
    page = scope |> Page.ensure!(unique_slug())
    "#{page.id}/main"
  end

  defp unique_slug do
    "test-#{System.unique_integer([:positive])}"
  end

  defp persisted_document_count(scope, room) do
    [page_id, document_key] = String.split(room, "/", parts: 2)

    PageDocument
    |> Ash.Query.filter(page_id == ^page_id and document_key == ^document_key)
    |> Ash.count!(scope: scope)
  end

  defp persisted_text(scope, room) do
    [page_id, document_key] = String.split(room, "/", parts: 2)
    page = Page.get!(page_id, scope: scope)
    doc = Yex.Doc.new()
    :ok = scope |> PageDocument.restore(page, document_key, doc)
    doc |> Yex.Doc.get_text("content") |> Yex.Text.to_string()
  end

  defp assert_eventually(assertion, attempts \\ 20)

  defp assert_eventually(assertion, attempts) when attempts > 0 do
    if assertion.() do
      assert true
    else
      Process.sleep(10)
      assert_eventually(assertion, attempts - 1)
    end
  end

  defp assert_eventually(_assertion, 0), do: flunk("condition did not become true")
end
