defmodule LexWeb.CollaborationChannel do
  use LexWeb, :channel

  require Logger

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Collaboration
  alias Lex.Wiki.Page
  alias Yex.Sync
  alias Yex.Sync.SharedDoc

  @membership_retry_interval 2_000

  @impl true
  def join("y_doc:" <> room, _payload, socket) do
    scope = socket.assigns.scope

    with {:ok, %{page: page}} <- Collaboration.fetch_room(scope, room),
         :ok <- Membership.subscribe(scope),
         :ok <- Lex.Access.Changes.subscribe(scope),
         :ok <- subscribe_profile(scope, page),
         {:ok, shared_doc} <- Collaboration.open_document(scope, room),
         :ok <- SharedDoc.observe(shared_doc) do
      send(self(), :assign_cursor_color)

      socket =
        socket
        |> assign(:membership_retry_timer, nil)
        |> assign(:membership_status, :active)
        |> assign(:page, page)
        |> assign(:room, room)
        |> assign(:shared_doc, shared_doc)

      {:ok, socket}
    else
      {:error, reason} when reason in [:invalid_room, :page_not_found] ->
        {:error, %{reason: inspect(reason)}}

      {:error, reason} ->
        Logger.warning("Could not join collaboration room #{inspect(room)}: #{inspect(reason)}")
        {:error, %{reason: ":document_unavailable"}}
    end
  end

  @impl true
  def handle_in(
        event,
        _payload,
        %{assigns: %{membership_status: :unavailable}} = socket
      )
      when event in ["yjs_sync", "yjs", "confirm_updates_applied"] do
    reject_membership_unavailable(socket)
  end

  def handle_in("yjs_sync", {:binary, message}, socket) when is_binary(message) do
    handle_in("yjs_sync", message, socket)
  end

  def handle_in("yjs_sync", message, socket) when is_binary(message) do
    with {:ok, socket} <- refresh_scope(socket) do
      case Sync.message_decode(message) do
        {:ok, {:sync, {:sync_step1, _state_vector}}} ->
          :ok = SharedDoc.start_sync(socket.assigns.shared_doc, message)
          {:noreply, socket}

        _message ->
          {:reply, {:error, %{reason: "invalid sync request"}}, socket}
      end
    else
      :inactive -> stop_inactive(socket)
      {:unavailable, socket} -> reject_membership_unavailable(socket)
    end
  end

  def handle_in("yjs", {:binary, message}, socket) when is_binary(message) do
    handle_in("yjs", message, socket)
  end

  def handle_in("yjs", message, socket) when is_binary(message) do
    with {:ok, socket} <- refresh_scope(socket) do
      %{scope: scope, page: page} = socket.assigns
      document_update? = Collaboration.document_update?(message)

      if !document_update? or can_edit_page?(scope, page) do
        membership = scope.membership

        :ok = SharedDoc.send_yjs_message(socket.assigns.shared_doc, message)
        :ok = Collaboration.record_update(socket.assigns.room, membership.id, message)

        {:noreply, socket}
      else
        {:reply, {:error, %{reason: "editing not permitted"}}, socket}
      end
    else
      :inactive -> stop_inactive(socket)
      {:unavailable, socket} -> reject_membership_unavailable(socket)
    end
  end

  def handle_in("confirm_updates_applied", _payload, socket) do
    with {:ok, socket} <- refresh_scope(socket) do
      _doc = SharedDoc.get_doc(socket.assigns.shared_doc)
      {:reply, {:ok, %{}}, socket}
    else
      :inactive -> stop_inactive(socket)
      {:unavailable, socket} -> reject_membership_unavailable(socket)
    end
  end

  @impl true
  def handle_info(:assign_cursor_color, socket) do
    hue = Lex.Collaboration.CursorColors.acquire(socket.assigns.room)
    push(socket, "cursor_hue", %{hue: hue})
    {:noreply, socket}
  end

  def handle_info(
        {:yjs, message, shared_doc},
        %{assigns: %{membership_status: :active, shared_doc: shared_doc}} = socket
      ) do
    push(socket, "yjs", {:binary, message})
    {:noreply, socket}
  end

  def handle_info(
        {:yjs, _message, shared_doc},
        %{assigns: %{membership_status: :unavailable, shared_doc: shared_doc}} = socket
      ) do
    {:noreply, socket}
  end

  def handle_info({Lex.Access.Changes, space_ids}, socket) do
    if socket.assigns.scope.space.id in space_ids,
      do: revalidate(socket),
      else: {:noreply, socket}
  end

  def handle_info(%Notification{resource: Membership}, socket), do: revalidate(socket)

  def handle_info(:retry_membership, socket) do
    socket = socket |> assign(:membership_retry_timer, nil)

    revalidate(socket)
  end

  defp revalidate(socket) do
    case refresh_scope(socket) do
      {:ok, socket} -> {:noreply, socket}
      :inactive -> {:stop, :normal, socket}
      {:unavailable, socket} -> {:noreply, socket}
    end
  end

  @impl true
  def terminate(_reason, %{assigns: %{shared_doc: shared_doc}}) do
    if Process.alive?(shared_doc) do
      Collaboration.close_document(shared_doc)
    end

    :ok
  end

  def terminate(_reason, _socket), do: :ok

  defp can_edit_page?(scope, page) do
    case scope |> Page.host(page) do
      {:ok, host} -> Page.Host.can_edit_page?(scope, host)
      {:error, _reason} -> false
    end
  end

  defp refresh_scope(socket) do
    scope = socket.assigns.scope

    scope
    |> Membership.get()
    |> case do
      {:ok, %{status: :active} = membership} ->
        refresh_document_access(socket, %{scope | membership: membership})

      {:ok, _membership} ->
        :inactive

      {:error, error} ->
        socket = socket |> mark_membership_unavailable(error)
        {:unavailable, socket}
    end
  end

  defp refresh_document_access(socket, scope) do
    case Page.get(socket.assigns.page.id, scope: scope, not_found_error?: false) do
      {:ok, %Page{} = page} ->
        recovering? = socket.assigns.membership_status == :unavailable

        socket =
          socket
          |> cancel_membership_retry()
          |> assign(:membership_status, :active)
          |> assign(:page, page)
          |> assign(:scope, scope)

        if recovering? do
          :ok = push(socket, "yjs_resync", %{})
        end

        {:ok, socket}

      {:ok, nil} ->
        :inactive

      {:error, error} ->
        socket = socket |> mark_membership_unavailable(error)
        {:unavailable, socket}
    end
  end

  defp subscribe_profile(_scope, %{membership_id: nil}), do: :ok

  defp subscribe_profile(scope, page) do
    with {:ok, %{user_id: user_id}} <-
           Ash.get(Membership, page.membership_id, tenant: page.space_id, authorize?: false) do
      if user_id == scope.user.id do
        :ok
      else
        scope |> Membership.subscribe(user_id)
      end
    end
  end

  defp mark_membership_unavailable(socket, error) do
    if socket.assigns.membership_status == :active do
      Logger.warning(
        "Could not verify collaboration membership for room #{inspect(socket.assigns.room)}: #{inspect(error)}"
      )
    end

    socket
    |> assign(:membership_status, :unavailable)
    |> schedule_membership_retry()
  end

  defp reject_membership_unavailable(socket) do
    {:reply, {:error, %{reason: "membership verification unavailable"}}, socket}
  end

  defp schedule_membership_retry(%{assigns: %{membership_retry_timer: nil}} = socket) do
    timer = Process.send_after(self(), :retry_membership, @membership_retry_interval)
    socket |> assign(:membership_retry_timer, timer)
  end

  defp schedule_membership_retry(socket), do: socket

  defp cancel_membership_retry(%{assigns: %{membership_retry_timer: nil}} = socket),
    do: socket

  defp cancel_membership_retry(socket) do
    Process.cancel_timer(socket.assigns.membership_retry_timer)
    socket |> assign(:membership_retry_timer, nil)
  end

  defp stop_inactive(socket) do
    {:stop, :normal, {:error, %{reason: "membership inactive"}}, socket}
  end
end
