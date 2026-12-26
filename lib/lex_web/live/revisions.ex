defmodule LexWeb.Live.Revisions do
  use LexWeb, :live_view
  use LiveDelegate, path: [:revisions]

  alias Ash.Notifier.Notification
  alias Lex.Accounts.MemberProfile
  alias Lex.Collaboration
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageRevision
  alias Lex.Wiki.PageRevisionContributor
  alias LexWeb.Components.Avatar
  alias LexWeb.Components.Tooltip
  alias LexWeb.Live.PageEditor
  alias LexWeb.Router.Path

  attr :active?, :boolean, required: true

  def button_toggle(assigns), do: __MODULE__.ButtonToggle.render(assigns)

  def on_mount(_params, _session, socket) do
    delegate_assign(socket, %{
      contributors: [],
      latest_number: nil,
      previous_lexical_state: nil,
      requested_number: nil,
      restoring?: false,
      selected: nil,
      selected_number: nil
    })
  end

  @impl true
  def handle_info(
        %Notification{
          resource: PageRevision,
          action: %{name: :create},
          data: %PageRevision{page_id: id}
        },
        %{assigns: %{page: %Page{id: id}}} = socket
      ) do
    requested_number = socket.assigns.revisions.requested_number
    message = socket.assigns[:page_saved_message] || "Saved"

    socket =
      socket
      |> reload(requested_number)
      |> Toast.put_toast(:success, message, duration: 3000)

    {:noreply, socket}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  def reload(%{assigns: %{live_action: :revisions}} = socket, requested_number) do
    %{page: page, scope: scope} = socket.assigns
    requested_number = parse_number!(requested_number)
    selection = selection!(scope, page, requested_number)

    socket
    |> delegate_assign(:contributors, contributors(scope, selection.selected))
    |> delegate_assign(:latest_number, selection.latest_number)
    |> delegate_assign(:previous_lexical_state, selection.previous_lexical_state)
    |> delegate_assign(:requested_number, requested_number)
    |> delegate_assign(:selected, selection.selected)
    |> delegate_assign(:selected_number, selection.selected_number)
  end

  def reload(socket, _requested_number) do
    page = socket.assigns.page
    latest_number = if page, do: PageRevision.latest_number!(socket.assigns.scope, page)
    delegate_assign(socket, :latest_number, latest_number)
  end

  defp selection!(_scope, nil, nil),
    do: %{latest_number: nil, previous_lexical_state: nil, selected: nil, selected_number: nil}

  defp selection!(_scope, nil, number), do: revision_not_found!(number)

  defp selection!(scope, page, number), do: scope |> PageRevision.selection!(page, number)

  defp contributors(_scope, nil), do: []

  defp contributors(scope, revision) do
    ids = PageRevisionContributor.membership_ids_by_revision(scope, [revision.id])
    membership_ids = Map.get(ids, revision.id, [])
    identities = MemberProfile.resolve_by_membership_ids(scope, membership_ids)

    Enum.flat_map(membership_ids, &List.wrap(identities[&1]))
  end

  def save_restored_event, do: delegate_event("save_restored")
  def preserve_event, do: delegate_event("preserve")
  def restore_started_event, do: "revision_restore_started"

  def previous_number(%{selected_number: number}) when is_integer(number) and number > 1,
    do: number - 1

  def previous_number(_revisions), do: nil

  def next_number(%{latest_number: latest, selected_number: number})
      when is_integer(latest) and is_integer(number) and number < latest,
      do: number + 1

  def next_number(_revisions), do: nil

  @impl true
  def handle_event("toggle", params, %{assigns: %{live_action: :revisions}} = socket) do
    handle_event("done", params, socket)
  end

  def handle_event("toggle", _params, socket) do
    socket =
      socket
      |> PageEditor.transition(fn socket ->
        %{host: host, scope: scope} = socket.assigns

        socket |> push_patch(to: Path.revisions(scope, host))
      end)

    {:noreply, socket}
  end

  def handle_event("done", _params, %{assigns: %{live_action: :revisions}} = socket) do
    %{host: host, scope: scope} = socket.assigns
    socket = socket |> push_patch(to: Path.to(scope, host))

    {:noreply, socket}
  end

  def handle_event("done", _params, socket), do: {:noreply, socket}

  def handle_event("start_restore", _params, socket) do
    %{scope: scope, host: host} = socket.assigns
    socket = socket |> start_restore(scope |> Page.Host.can_edit_page?(host))

    {:noreply, socket}
  end

  def handle_event("save_restored", params, socket) do
    socket
    |> save_restored(params, fn socket ->
      %{scope: scope, host: host} = socket.assigns
      socket |> push_patch(to: Path.to(scope, host))
    end)
  end

  def handle_event("preserve", %{"documents" => documents}, socket)
      when is_list(documents) do
    scope = socket.assigns.scope
    page = socket.assigns.page

    scope
    |> Collaboration.save(page, documents)
    |> case do
      :ok ->
        {:reply, %{ok: true}, socket}

      {:error, _reason} ->
        restore_failed(socket)
    end
  end

  def handle_event("preserve", _params, socket), do: restore_failed(socket)

  def start_restore(
        %{assigns: %{live_action: :revisions, revisions: %{selected: %PageRevision{} = revision}}} =
          socket,
        true
      ) do
    socket
    |> delegate_assign(:restoring?, true)
    |> push_event(restore_started_event(), %{
      lexical_state: revision.lexical_state,
      revision_id: revision.id
    })
  end

  def start_restore(socket, _can_edit?), do: socket

  def save_restored(socket, %{"documents" => documents, "revision_id" => revision_id}, next)
      when is_list(documents) do
    %{page: page, scope: scope} = socket.assigns

    scope
    |> Collaboration.save(page, documents, revision_id)
    |> case do
      :ok ->
        socket =
          socket
          |> delegate_assign(:restoring?, false)
          |> Toast.put_toast(:info, "Revision restored")
          |> next.()

        {:reply, %{ok: true}, socket}

      {:error, _reason} ->
        restore_failed(socket)
    end
  end

  def save_restored(socket, _params, _next), do: restore_failed(socket)

  defp restore_failed(socket) do
    socket =
      socket
      |> delegate_assign(:restoring?, false)
      |> Toast.put_toast(:error, "Could not restore the revision")

    {:reply, %{ok: false}, socket}
  end

  defp parse_number!(nil), do: nil
  defp parse_number!(value) when is_integer(value) and value > 0, do: value

  defp parse_number!(value) do
    case Integer.parse(value) do
      {number, ""} when number > 0 -> number
      _other -> revision_not_found!(value)
    end
  end

  defp revision_not_found!(revision_number) do
    raise Ash.Error.Query.NotFound,
      resource: Lex.Wiki.PageRevision,
      primary_key: %{number: revision_number}
  end

  attr :can_edit?, :boolean, required: true
  attr :revision_path, {:fun, 1}, required: true
  attr :revisions, :map, required: true
  attr :scope, Lex.Scope, required: true

  def render_dialog(assigns) do
    ~H"""
    <div :if={@revisions.selected}>
      <h2 class="small-caps text-lg inline">Version</h2>

      <span class="ml-2">
        <span class="font-bold">{@revisions.selected_number}</span>
        <span class="font-bold text-base-content/75">/</span>
        <span class="text-sm">{@revisions.latest_number}</span>
      </span>

      <span class="mx-1 text-base-content/75">-</span>

      <span class="text-sm text-base-content/75">
        {Utils.Time.relative(@revisions.selected.inserted_at)}
      </span>
    </div>

    <div :if={is_nil(@revisions.selected)}>
      No versions yet
    </div>

    <div
      :if={@revisions.selected}
      class={[
        "flex items-end justify-between gap-3"
      ]}
    >
      <div class="grid grow gap-0">
        <div
          :if={@revisions.contributors != []}
          class="flex items-center gap-3"
          data-testid="revision-contributors"
        >
          <div class="flex flex-wrap gap-2">
            <Tooltip.render
              :for={contributor <- @revisions.contributors}
              alignment="start"
            >
              <.link
                navigate={Path.to(@scope, contributor)}
                aria-label={MemberProfile.label(contributor)}
              >
                <Avatar.render for={contributor} />
              </.link>
              <:tooltip>{MemberProfile.label(contributor)}</:tooltip>
            </Tooltip.render>
          </div>
        </div>
      </div>

      <div class="flex gap-1">
        <.link
          :if={previous_number(@revisions)}
          aria-label="Previous revision"
          class="btn btn-square hover:btn-info"
          id="previous-revision"
          patch={@revision_path.(previous_number(@revisions))}
        >
          <.icon name="hero-chevron-left-micro" class="size-4" />
        </.link>
        <button
          :if={!previous_number(@revisions)}
          aria-label="Previous revision"
          class="btn btn-square hover:btn-info btn-ghost"
          disabled
          id="previous-revision"
          type="button"
        >
          <.icon name="hero-chevron-left-micro" class="size-4" />
        </button>
        <.link
          :if={next_number(@revisions)}
          aria-label="Next revision"
          class="btn btn-square hover:btn-info"
          id="next-revision"
          patch={@revision_path.(next_number(@revisions))}
        >
          <.icon name="hero-chevron-right-micro" class="size-4" />
        </.link>
        <button
          :if={!next_number(@revisions)}
          aria-label="Next revision"
          class="btn btn-square hover:btn-info btn-ghost"
          disabled
          id="next-revision"
          type="button"
        >
          <.icon name="hero-chevron-right-micro" class="size-4" />
        </button>

        <button
          :if={@can_edit?}
          aria-label="Restore revision"
          class="btn btn-info rounded"
          disabled={@revisions.restoring?}
          phx-click="revisions:start_restore"
          type="button"
        >
          <span
            :if={@revisions.restoring?}
            class="loading loading-spinner loading-xs"
          />
          <span>Restore</span>
        </button>
      </div>
    </div>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <% user = @scope.user %>

    <div
      :if={@revisions.selected}
      class="lexical-editor"
      data-collaborator-display-name={@scope.membership.display_name}
      data-collaborator-hue={user.hue}
      data-save-page-event={assigns[:"data-save-page-event"]}
      data-lexical-state={Jason.encode!(@revisions.selected.lexical_state)}
      data-load-page-content-event={assigns[:"data-load-page-content-event"]}
      data-page-id={assigns[:"data-page-id"]}
      data-pages={assigns[:"data-pages"]}
      data-previous-lexical-state={Jason.encode!(@revisions.previous_lexical_state)}
      data-resolve-page-event={assigns[:"data-resolve-page-event"]}
      data-space-id={assigns[:"data-space-id"]}
      id={"revision-preview-#{@revisions.selected.id}"}
      phx-hook="LexicalRevisionPreview"
      phx-update="ignore"
    >
    </div>
    """
  end
end
