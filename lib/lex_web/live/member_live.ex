defmodule LexWeb.MemberLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Topics.Tagging
  alias Lex.Wiki.Page
  alias LexWeb.Components.Avatar
  alias LexWeb.Layouts
  alias LexWeb.Live.PageEditor
  alias LexWeb.Live.Revisions
  alias LexWeb.MemberLive.Info
  alias LexWeb.MemberLive.Taggings
  alias LexWeb.PageLive.PageRepository
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:taggings, Taggings)
  delegate(:revisions, Revisions, info: false)
  delegate(:ui, UI)
  delegate(:editing, PageEditor.Editing, info: false)
  delegate(:info, Info, info: false, mount: false)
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
          |> assign(:host, profile)
          |> delegate_mount(params, session)
          |> assign(:page_saved_message, "Profile updated")
          |> PageEditor.load_description()
          |> PageRepository.reload()

        {:ok, socket}

      {:error, _error} ->
        {:ok,
         socket
         |> assign(:host, nil)
         |> Toast.put_toast(:error, "Member not found")
         |> push_navigate(to: Path.to(scope.space))}
    end
  end

  @impl true
  def handle_params(
        %{"member_slug" => slug} = params,
        _uri,
        %{assigns: %{host: %{slug: slug}}} = socket
      ) do
    socket =
      socket
      |> PageEditor.refresh_content()
      |> Revisions.reload(params["revision_number"])

    {:noreply, socket}
  end

  def handle_params(_params, _uri, %{assigns: %{host: nil}} = socket), do: {:noreply, socket}

  def handle_params(_params, uri, socket) do
    socket = socket |> push_navigate(to: URI.parse(uri).path)

    {:noreply, socket}
  end

  @impl true
  def handle_info(
        %Notification{resource: Membership, data: %{id: id, status: status}},
        %{assigns: %{host: %{id: id}, scope: scope}} = socket
      )
      when status != :active do
    socket =
      socket
      |> Toast.put_toast(:error, "This profile is no longer accessible")
      |> push_navigate(to: Path.members(scope))

    {:noreply, socket}
  end

  def handle_info(%Notification{resource: Membership}, socket) do
    {:noreply, socket}
  end

  @impl true
  def handle_info(%{resource: Tagging} = message, socket) do
    Taggings.handle_info(message, socket)
  end

  @impl true
  def handle_info(%Notification{} = notification, socket) do
    socket = socket |> PageEditor.handle_notification(notification)

    {:noreply, socket}
  end

  @impl true
  def handle_event("close_dialog", _params, socket) do
    socket = socket |> assign(live_action: :show)

    {:noreply, socket}
  end

  defp dialog?(live_action), do: live_action not in [:show, :editing]

  @impl true
  def render(assigns) do
    show_extras? = assigns.live_action not in [:editing, :revisions]
    can_edit? = Page.Host.can_edit_page?(assigns.scope, assigns.host)

    assigns =
      assigns
      |> assign(:can_edit?, can_edit?)
      |> assign(:show_extras?, show_extras?)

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
          close_event={@show_extras? && dialog?(@live_action) && "close_dialog"}
          dialog?={dialog?(@live_action)}
          done_event={PageEditor.done_event(@live_action)}
        >
          <:crumb>
            <.link navigate={Path.members(@scope)} class="opacity-80 hover:opacity-100 transition">Members</.link>
          </:crumb>

          <:title>
            {@host.display_name}
          </:title>

          <:actions>
            <.action_buttons can_edit?={@can_edit?} />
          </:actions>

          <:dialog>
            <Info.render :if={@live_action == :info} member={@host} />

            <Taggings.render_form
              :if={@live_action == :add_tagging || @live_action == :edit_tagging}
              mode={@live_action}
              taggings={@taggings}
            />

            <Taggings.render_sorting :if={@live_action == :sort_taggings} taggings={@taggings} />

            <Revisions.render_dialog
              :if={@live_action == :revisions}
              can_edit?={@can_edit?}
              revision_path={&Path.to(@scope, @host, &1)}
              revisions={@revisions}
              scope={@scope}
            />
          </:dialog>

          <:toolbar>
            <PageEditor.toolbar_target :if={@page} page={@page} />
          </:toolbar>
        </Layouts.page_head>
      </:page_head>

      <div class="" inert={@live_action == :sort_taggings}>
        <Avatar.render
          :if={@show_extras?}
          class="clickable mt-4"
          for={@host}
          size="2xl"
        />

        <div :if={@show_extras?} class="flex mb-2">
          <%= if @taggings.list.groups |> length() > 0 do %>
            <div class="ml-auto">
              <Taggings.button_sort mode={@live_action} />
              <Taggings.button_add mode={@live_action} />
            </div>
          <% else %>
            <div class="ml-auto bg-base-100 rounded-box pl-4 pr-2 py-2 flex items-center gap-2">
              <span :if={@taggings.own_profile?}>Add interests</span>
              <span :if={!@taggings.own_profile?}>Endorse</span>
              <Taggings.button_add mode={@live_action} />
            </div>
          <% end %>
        </div>

        <Taggings.render_list
          :if={@show_extras?}
          taggings={@taggings.list}
          own_profile?={@taggings.own_profile?}
          scope={@scope}
        />

        <div class={[
          @show_extras? && "mt-4 max-h-64 overflow-y-auto"
        ]}>
          <PageEditor.content
            :if={@page && (@live_action in [:editing, :revisions] || @has_description?)}
            can_edit?={@can_edit?}
            saving?={@editing.saving?}
            live_action={@live_action}
            page={@page}
            page_repository={@page_repository}
            revisions={@revisions}
            scope={@scope}
          />
        </div>
      </div>
    </Layouts.app>
    """
  end

  attr :can_edit?, :boolean, required: true

  defp action_buttons(assigns) do
    ~H"""
    <Info.button_toggle active?={false} />

    <Revisions.button_toggle active?={false} />

    <PageEditor.edit_button
      :if={@can_edit?}
      active?={false}
      saving?={false}
    />
    """
  end
end
