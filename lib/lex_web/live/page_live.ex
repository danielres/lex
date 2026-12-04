defmodule LexWeb.PageLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Ash.Notifier.Notification
  alias Lex.Wiki
  alias Lex.Wiki.Page
  alias LexWeb.Components.Shortcut
  alias LexWeb.Live.PageEditor
  alias LexWeb.Live.Rename
  alias LexWeb.PageLive.Creation
  alias LexWeb.PageLive.Info
  alias LexWeb.PageLive.Navigation
  alias LexWeb.PageLive.Notifications
  alias LexWeb.PageLive.PageRepository
  alias LexWeb.PageLive.Revisions
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:creation, Creation, info: false)
  delegate(:rename, Rename, info: false)
  delegate(:editing, PageEditor.Editing, info: false)
  delegate(:info, Info, info: false, mount: false)
  delegate(:page_repository, PageRepository, info: false)
  delegate(:revisions, Revisions, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    socket =
      socket
      |> delegate_mount(params, session)
      |> PageEditor.configure(&prepare_page/1, &return_to_page/1)

    if connected?(socket), do: Wiki.subscribe()
    {:ok, socket}
  end

  @impl true
  def handle_params(params, _uri, socket),
    do: Navigation.handle_params(socket, params)

  @impl true
  def handle_info(%Notification{} = notification, socket) do
    socket
    |> PageRepository.refresh(notification)
    |> Notifications.handle(notification)
  end

  def dialog?(live_action) do
    live_action == :info ||
      live_action == :rename ||
      live_action == :revisions
  end

  @impl true
  def render(assigns) do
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
          :if={@page}
          toolbar?={@live_action == :editing}
          dialog?={dialog?(@live_action)}
          close_event={@live_action == :info && "close_dialog"}
          collapse?={@live_action == :editing}
        >
          <:crumb><.link navigate={Path.wiki(@scope)} class="clickable">Wiki</.link></:crumb>

          <:title>
            {@page.name}

            <span class="ml-2">
              <Rename.button_edit
                :if={
                  @live_action == :info && @page.slug != "home" && Ash.can?({@page, :rename}, @scope)
                }
                label="Edit page name"
              />
            </span>
          </:title>

          <:actions>
            <.action_buttons
              editing={@editing}
              live_action={@live_action}
              page={@page}
              scope={@scope}
            />
          </:actions>

          <:dialog>
            <div :if={@live_action == :rename} class="pt-4">
              <Rename.render_form
                form={@rename.form}
                label="Page title"
                path_prefix="/wiki/"
                deletable?={Ash.can?({@page, :destroy}, @scope)}
              />
            </div>
            <Info.render :if={@live_action == :info} page={@page} scope={@scope} info={@info} />

            <Revisions.render_dialog
              :if={@live_action == :revisions}
              page={@page}
              revisions={@revisions}
              scope={@scope}
            />
          </:dialog>

          <:toolbar>
            <PageEditor.toolbar_target page={@page} />
          </:toolbar>
        </Layouts.page_head>
      </:page_head>

      <Creation.render :if={@page == nil} creation={@creation} scope={@scope} />

      <div
        :if={@page}
        class={["stacked flex-1"]}
      >
        <section
          class={[
            "flex min-w-0 flex-col",
            @live_action == :revisions && "invisible"
          ]}
          id="current-page-editor"
          inert={@live_action == :revisions}
        >
          <PageEditor.render
            editable?={can?(@scope, :edit_pages) && @live_action == :editing && !@editing.saving?}
            page={@page}
            page_repository={@page_repository}
            scope={@scope}
          />
        </section>

        <section
          :if={@live_action == :revisions}
          class="w-full min-w-0"
          id="page-revisions"
        >
          <PageEditor.render_revision
            page={@page}
            page_repository={@page_repository}
            revisions={@revisions}
            scope={@scope}
          />
        </section>
      </div>
    </Layouts.app>
    """
  end

  attr :editing, :map, required: true
  attr :live_action, :atom, required: true
  attr :page, Lex.Wiki.Page, required: true
  attr :scope, Lex.Scope, required: true

  defp action_buttons(assigns) do
    ~H"""
    <Info.button_toggle active?={@live_action == :info} />

    <Revisions.button_toggle
      active?={@live_action == :revisions}
      page={@page}
      scope={@scope}
    />

    <Shortcut.render key="e" direction="bottom">
      <PageEditor.edit_button
        :if={can?(@scope, :edit_pages)}
        saving?={@editing.saving?}
        active?={@live_action == :editing}
      />
    </Shortcut.render>
    """
  end

  def handle_event(
        "rename:open",
        _params,
        %{assigns: %{live_action: :info, page: %Page{} = page, scope: scope}} = socket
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
        %{assigns: %{live_action: :rename, page: page, scope: scope}} = socket
      ) do
    {:noreply, Rename.delete(socket, page, "page", Path.wiki(scope))}
  end

  def handle_event("close_dialog", _params, socket) do
    {:noreply, socket |> Rename.clear() |> assign(:live_action, :show)}
  end

  defp return_to_page(%{assigns: %{scope: scope, page: page}} = socket) do
    socket |> push_patch(replace: true, to: Path.to(scope, page))
  end

  defp prepare_page(%{assigns: %{scope: scope, page: page}}) do
    if Page.can_edit_page?(scope, page), do: {:ok, page}, else: {:error, :editing_not_permitted}
  end
end
