defmodule LexWeb.PageLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Ash.Notifier.Notification
  alias Lex.Wiki
  alias Lex.Wiki.Page
  alias LexWeb.Live.PageEditor
  alias LexWeb.Live.Rename
  alias LexWeb.PageLive.Creation
  alias LexWeb.PageLive.Info
  alias LexWeb.PageLive.Navigation
  alias LexWeb.PageLive.PageRepository
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:creation, Creation, info: false)
  delegate(:rename, Rename, info: false)
  delegate(:editing, PageEditor.Editing, info: false)
  delegate(:info, Info, info: false, mount: false)
  delegate(:page_repository, PageRepository, info: false)
  delegate(:revisions, PageEditor.Revisions, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    socket =
      socket
      |> delegate_mount(params, session)
      |> assign(:page_saved_message, "Page updated")

    if connected?(socket), do: Wiki.subscribe()
    {:ok, socket}
  end

  @impl true
  def handle_params(params, _uri, socket),
    do: Navigation.handle_params(socket, params)

  @impl true
  def handle_info(%Notification{} = notification, socket) do
    socket =
      socket
      |> PageEditor.handle_notification(notification)
      |> Navigation.handle_notification(notification)

    {:noreply, socket}
  end

  def dialog?(live_action) do
    live_action == :info ||
      live_action == :rename ||
      live_action == :revisions
  end

  @impl true
  def render(assigns) do
    can_edit? = Page.Host.can_edit_page?(assigns.scope, assigns.host)
    assigns = assigns |> assign(:can_edit?, can_edit?)

    ~H"""
    <Layouts.app
      active="wiki"
      flash={@flash}
      scope={@scope}
      socket={@socket}
      ui={@ui}
    >
      <:page_head>
        <Layouts.page_head
          :if={@host}
          toolbar?={@live_action == :editing}
          dialog?={dialog?(@live_action)}
          close_event={@live_action == :info && "close_dialog"}
          collapse?={@live_action == :editing}
        >
          <:crumb><.link navigate={Path.wiki(@scope)} class="clickable">Wiki</.link></:crumb>

          <:title>
            {@host.name}

            <span class="ml-2">
              <Rename.button_edit
                :if={
                  @live_action == :info && @host.slug != "home" && Ash.can?({@host, :rename}, @scope)
                }
                label="Edit page name"
              />
            </span>
          </:title>

          <:actions>
            <.action_buttons
              can_edit?={@can_edit?}
              editing={@editing}
              live_action={@live_action}
            />
          </:actions>

          <:dialog>
            <div :if={@live_action == :rename} class="pt-4">
              <Rename.render_form
                form={@rename.form}
                label="Page title"
                path_prefix="/wiki/"
                deletable?={Ash.can?({@host, :destroy}, @scope)}
              />
            </div>
            <Info.render :if={@live_action == :info} page={@host} scope={@scope} info={@info} />

            <PageEditor.versions_dialog
              :if={@live_action == :revisions}
              can_edit?={@can_edit?}
              host={@host}
              revisions={@revisions}
              scope={@scope}
            />
          </:dialog>

          <:toolbar>
            <PageEditor.toolbar_target page={@page} />
          </:toolbar>
        </Layouts.page_head>
      </:page_head>

      <Creation.render :if={@host == nil} creation={@creation} scope={@scope} />

      <PageEditor.content
        :if={@page}
        class="flex-1"
        can_edit?={@can_edit?}
        saving?={@editing.saving?}
        live_action={@live_action}
        page={@page}
        page_repository={@page_repository}
        revisions={@revisions}
        scope={@scope}
      />
    </Layouts.app>
    """
  end

  attr :can_edit?, :boolean, required: true
  attr :editing, :map, required: true
  attr :live_action, :atom, required: true

  defp action_buttons(assigns) do
    ~H"""
    <Info.button_toggle active?={@live_action == :info} />

    <PageEditor.versions_button active?={@live_action == :revisions} />

    <PageEditor.edit_button
      :if={@can_edit?}
      saving?={@editing.saving?}
      active?={@live_action == :editing}
    />
    """
  end

  def handle_event(
        "rename:open",
        _params,
        %{assigns: %{live_action: :info, host: %Page{} = page, scope: scope}} = socket
      )
      when page.slug != "home" do
    if Ash.can?({page, :rename}, scope) do
      {:noreply, Rename.open(socket, page)}
    else
      {:noreply, socket}
    end
  end

  def handle_event(
        "rename:delete",
        _params,
        %{assigns: %{live_action: :rename, host: page, scope: scope}} = socket
      ) do
    {:noreply, Rename.delete(socket, page, "page", Path.wiki(scope))}
  end

  def handle_event("close_dialog", _params, socket) do
    {:noreply, socket |> Rename.clear() |> assign(:live_action, :show)}
  end
end
