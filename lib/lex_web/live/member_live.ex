defmodule LexWeb.MemberLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Lex.Accounts.Membership
  alias Lex.Topics.Tagging
  alias LexWeb.Components.Avatar
  alias LexWeb.Layouts
  alias LexWeb.Live.PageEditor
  alias LexWeb.MemberLive.Taggings
  alias LexWeb.PageLive.PageRepository
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:taggings, Taggings)
  delegate(:revisions, PageEditor.Revisions, info: false)
  delegate(:ui, UI)
  delegate(:editing, PageEditor.Editing, info: false)
  delegate(:page_repository, PageRepository, info: false)

  @impl true
  def mount(params, session, socket) do
    if connected?(socket), do: Lex.Wiki.subscribe()
    scope = socket.assigns.scope
    slug = params["member_slug"]
    result = slug |> Membership.get_active_by_slug(scope: scope)

    case result do
      {:ok, profile} ->
        if connected?(socket), do: Membership.subscribe(scope, profile.user_id)

        socket =
          socket
          |> assign(:live_action, :show)
          |> assign(:profile, profile)
          |> delegate_mount(params, session)
          |> PageEditor.configure(:profile, &prepare_description/1, &PageEditor.refresh_content/1)
          |> PageEditor.load_description(profile)
          |> PageRepository.reload()

        {:ok, socket}

      {:error, _error} ->
        {:ok,
         socket
         |> assign(:profile, nil)
         |> Toast.put_toast(:error, "Member not found")
         |> push_navigate(to: Path.to(scope.space))}
    end
  end

  @impl true
  def handle_info(
        %Ash.Notifier.Notification{resource: Membership, data: %{id: id, status: status}},
        %{assigns: %{profile: %{id: id}, scope: scope}} = socket
      )
      when status != :active do
    socket =
      socket
      |> Toast.put_toast(:error, "This profile is no longer accessible")
      |> push_navigate(to: Path.members(scope))

    {:noreply, socket}
  end

  def handle_info(%Ash.Notifier.Notification{resource: Membership}, socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_info(%{resource: Tagging} = message, socket) do
    Taggings.handle_info(message, socket)
  end

  @impl true
  def handle_info(%Ash.Notifier.Notification{resource: resource} = notification, socket)
      when resource in [Lex.Wiki.Page, Lex.Wiki.PageDocument] do
    profile = socket.assigns.profile

    socket =
      socket
      |> PageRepository.refresh(notification)
      |> PageEditor.refresh_description(profile, notification)

    {:noreply, socket}
  end

  def handle_info(%Ash.Notifier.Notification{resource: Lex.Wiki.PageRevision}, socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_event("close_dialog", _params, socket) do
    {:noreply, assign(socket, :live_action, :show)}
  end

  defp dialog?(live_action), do: live_action not in [:show, :editing]

  @impl true
  def render(assigns) do
    can_edit? = Membership.can_edit_page?(assigns.scope, assigns.profile)
    assigns = assigns |> assign(:can_edit?, can_edit?)

    ~H"""
    <Layouts.app
      active="members"
      flash={@flash}
      scope={@scope}
      socket={@socket}
      ui={@ui}
    >
      <:page_head>
        <Layouts.page_head
          collapse?={@live_action == :editing}
          toolbar?={@live_action == :editing}
          close_event={dialog?(@live_action) && "close_dialog"}
          dialog?={dialog?(@live_action)}
        >
          <:crumb>
            <.link navigate={Path.members(@scope)} class="opacity-80 hover:opacity-100 transition">Members</.link>
          </:crumb>

          <:title>
            {@profile.display_name}
          </:title>

          <:actions>
            <.action_buttons
              can_edit?={@can_edit?}
              editing={@editing}
              live_action={@live_action}
            />
          </:actions>

          <:dialog>
            <Taggings.render_form
              :if={@live_action == :add_tagging || @live_action == :edit_tagging}
              mode={@live_action}
              taggings={@taggings}
            />

            <Taggings.render_sorting :if={@live_action == :sort_taggings} taggings={@taggings} />
          </:dialog>

          <:toolbar>
            <PageEditor.toolbar_target :if={@page} page={@page} />
          </:toolbar>
        </Layouts.page_head>
      </:page_head>

      <div class="space-y-4" inert={@live_action == :sort_taggings}>
        <Avatar.render
          :if={@live_action != :editing}
          class="clickable"
          for={@profile}
          size="xl"
        />

        <div class={[
          @live_action != :editing && "max-h-64 overflow-y-auto"
        ]}>
          <PageEditor.render
            :if={@live_action == :editing || @has_description?}
            editable?={@can_edit? && @live_action == :editing && !@editing.saving?}
            page={@page}
            page_repository={@page_repository}
            scope={@scope}
          />
        </div>

        <Taggings.render_list
          :if={@live_action != :editing}
          taggings={@taggings.list}
          own_profile?={@taggings.own_profile?}
          scope={@scope}
        />

        <div>Member for: {Utils.Time.relative(@profile.inserted_at)}</div>
      </div>
    </Layouts.app>
    """
  end

  attr :can_edit?, :boolean, required: true
  attr :editing, :map, required: true
  attr :live_action, :atom, required: true

  defp action_buttons(assigns) do
    ~H"""
    <Taggings.render_actions mode={@live_action} />

    <PageEditor.edit_button
      :if={@can_edit?}
      active?={@live_action == :editing}
      saving?={@editing.saving?}
    />
    """
  end

  defp prepare_description(%{assigns: %{scope: scope, profile: profile}}) do
    with {:ok, current} <- Ash.get(Membership, profile.id, scope: scope) do
      scope |> Lex.Wiki.Page.ensure_description(current)
    end
  end
end
