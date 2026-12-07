defmodule LexWeb.Live.PageEditor.Editing do
  use LexWeb, :live_view
  use LiveDelegate, path: [:editing]

  require Logger

  alias Lex.Accounts.Membership
  alias Lex.Collaboration
  alias Lex.Wiki.Page
  alias LexWeb.Router.Path

  def button_toggle(assigns), do: __MODULE__.ButtonToggle.render(assigns)

  def on_mount(_params, _session, socket) do
    socket
    |> delegate_assign(%{
      after_save: nil,
      saving?: false
    })
  end

  def save_event, do: delegate_event("save")
  def save_request_event, do: "page_save_requested"

  @impl true
  def handle_event("toggle", params, %{assigns: %{live_action: :editing}} = socket) do
    handle_event("done", params, socket)
  end

  def handle_event("toggle", _params, %{assigns: %{editing: %{saving?: true}}} = socket),
    do: {:noreply, socket}

  def handle_event("toggle", _params, socket) do
    host = socket.assigns.host
    socket = socket |> start_editing(&Page.Host.prepare_page(&1, host))

    {:noreply, socket}
  end

  def handle_event("done", _params, %{assigns: %{live_action: :editing}} = socket) do
    socket =
      socket
      |> transition(fn socket ->
        %{scope: scope, host: host} = socket.assigns

        socket
        |> assign(:live_action, :show)
        |> push_patch(replace: true, to: Path.to(scope, host))
      end)

    {:noreply, socket}
  end

  def handle_event("done", _params, socket), do: {:noreply, socket}

  def handle_event("save", _params, %{assigns: %{live_action: action, editing: editing}} = socket)
      when action != :editing or not editing.saving? do
    {:reply, %{ok: false}, socket}
  end

  def handle_event("save", %{"documents" => documents}, socket)
      when is_list(documents) do
    scope = socket.assigns.scope

    with %Page{} = page <- socket.assigns[:page],
         :ok <- scope |> Collaboration.save(page, documents) do
      socket = socket |> finish_editing()

      {:reply, %{ok: true}, socket}
    else
      nil ->
        save_failed(socket)

      {:error, reason} ->
        Logger.error("Could not save document: #{inspect(reason)}")
        save_failed(socket)
    end
  end

  def handle_event("save", %{"error" => reason}, socket) do
    Logger.error("Could not collect document snapshots: #{inspect(reason)}")

    save_failed(socket)
  end

  def handle_event("save", params, socket) do
    Logger.error("Received invalid page save payload: #{inspect(params)}")

    save_failed(socket)
  end

  def start_editing(socket, prepare_page) do
    scope = socket.assigns.scope

    with {:ok, %Lex.Scope{} = current_scope} <-
           Membership.Access.fetch_scope(scope.user, scope.space.id),
         {:ok, %Page{} = page} <- current_scope |> prepare_page.() do
      socket
      |> assign(:scope, current_scope)
      |> assign(:page, page)
      |> assign(:live_action, :editing)
    else
      _ -> socket |> Toast.put_toast(:error, "Could not open the document for editing")
    end
  end

  def transition(%{assigns: %{live_action: :editing, editing: editing}} = socket, next) do
    if editing.saving? do
      socket
    else
      socket
      |> delegate_assign(:saving?, true)
      |> delegate_assign(:after_save, next)
      |> push_event(save_request_event(), %{})
    end
  end

  def transition(socket, next), do: next.(socket)

  defp finish_editing(socket) do
    next = socket.assigns.editing.after_save

    socket =
      socket
      |> delegate_assign(:saving?, false)
      |> delegate_assign(:after_save, nil)

    next.(socket)
  end

  defp save_failed(socket) do
    socket =
      socket
      |> delegate_assign(:saving?, false)
      |> delegate_assign(:after_save, nil)
      |> Toast.put_toast(:error, "Could not save the document")

    {:reply, %{ok: false}, socket}
  end
end
