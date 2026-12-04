defmodule LexWeb.Live.PageEditor do
  use LexWeb, :html

  alias LexWeb.Live.PageEditor.Editing
  alias LexWeb.Live.PageEditor.Revisions
  alias LexWeb.PageLive.PageRepository

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageDocument
  alias Lex.Wiki.PageRevision

  def configure(socket, host_key, prepare_page, on_done, saved_message) do
    socket
    |> Editing.configure(prepare_page, on_done)
    |> Revisions.configure(host_key)
    |> assign(:page_saved_message, saved_message)
  end

  def load_revisions(socket, requested_number), do: Revisions.reload(socket, requested_number)

  def handle_notification(socket, notification) do
    socket
    |> PageRepository.refresh(notification)
    |> refresh_page(notification)
  end

  def host_path(socket, host), do: Revisions.host_path(socket, host)

  attr :active?, :boolean, required: true

  def versions_button(assigns), do: Revisions.button_toggle(assigns)

  attr :can_edit?, :boolean, required: true
  attr :host, :any, required: true
  attr :revisions, :map, required: true
  attr :scope, Lex.Scope, required: true

  def versions_dialog(assigns), do: Revisions.render_dialog(assigns)

  def transition(socket, next), do: Editing.transition(socket, next)

  attr :active?, :boolean, required: true
  attr :saving?, :boolean, required: true

  def edit_button(assigns), do: Editing.button_toggle(assigns)

  def load_description(socket, owner) do
    {:ok, page} = socket.assigns.scope |> Page.description(owner)

    socket
    |> assign(:page, page)
    |> refresh_content()
  end

  def refresh_content(socket) do
    %{page: page, scope: scope} = socket.assigns

    has_content? =
      case page && PageDocument.get_content(scope, page, "main") do
        {:ok, %{lexical_state: state}} when is_map(state) -> true
        _ -> false
      end

    socket |> assign(:has_description?, has_content?)
  end

  defp refresh_page(
         %{assigns: %{page: %Page{id: id}, revisions: revisions, page_saved_message: message}} =
           socket,
         %Notification{
           resource: PageRevision,
           action: %{name: :create},
           data: %PageRevision{page_id: id}
         }
       ) do
    socket
    |> Revisions.reload(revisions.requested_number)
    |> Toast.put_toast(:success, message, duration: 3000)
  end

  defp refresh_page(
         %{assigns: %{topic: %Topic{id: id} = topic}} = socket,
         %Notification{
           resource: Page,
           action: %{name: :create_topic_description},
           data: %Page{topic_id: id}
         }
       ) do
    socket |> load_description(topic)
  end

  defp refresh_page(
         %{assigns: %{profile: %Membership{id: id} = profile}} = socket,
         %Notification{
           resource: Page,
           action: %{name: :create_member_description},
           data: %Page{membership_id: id}
         }
       ) do
    socket |> load_description(profile)
  end

  defp refresh_page(
         %{assigns: %{page: %Page{id: id, topic_id: topic_id, membership_id: membership_id}}} =
           socket,
         %Notification{
           resource: PageDocument,
           action: %{name: :save},
           data: %{page_id: id, document_key: "main"}
         }
       )
       when not is_nil(topic_id) or not is_nil(membership_id) do
    socket |> refresh_content()
  end

  defp refresh_page(socket, _notification), do: socket

  attr :can_edit?, :boolean, required: true
  attr :class, :string, default: nil
  attr :live_action, :atom, required: true
  attr :page, Lex.Wiki.Page, required: true
  attr :page_repository, :map, required: true
  attr :revisions, :map, required: true
  attr :saving?, :boolean, required: true
  attr :scope, Lex.Scope, required: true

  def content(assigns) do
    editable? = assigns.can_edit? && assigns.live_action == :editing && !assigns.saving?
    assigns = assigns |> assign(:editable?, editable?)

    ~H"""
    <div class={["stacked", @class]}>
      <section
        class={["flex min-w-0 flex-col", @live_action == :revisions && "invisible"]}
        id="current-page-editor"
        inert={@live_action == :revisions}
      >
        <.render
          editable?={@editable?}
          page={@page}
          page_repository={@page_repository}
          scope={@scope}
        />
      </section>
      <section :if={@live_action == :revisions} class="w-full min-w-0" id="page-revisions">
        <.render_revision
          page={@page}
          page_repository={@page_repository}
          revisions={@revisions}
          scope={@scope}
        />
      </section>
    </div>
    """
  end

  attr :page, Lex.Wiki.Page, required: true
  attr :page_repository, :map, required: true
  attr :revisions, :map, required: true
  attr :scope, Lex.Scope, required: true

  defp render_revision(assigns) do
    ~H"""
    <Revisions.render
      data-save-page-event={PageRepository.save_event()}
      data-load-page-content-event={PageRepository.load_content_event()}
      data-page-id={@page.id}
      data-pages={PageRepository.encode(@page_repository, @scope)}
      data-resolve-page-event={PageRepository.resolve_event()}
      data-space-id={@scope.space.id}
      page={@page}
      revisions={@revisions}
      scope={@scope}
      page_repository={@page_repository}
    />
    """
  end

  attr :editable?, :boolean, required: true
  attr :page, Lex.Wiki.Page, required: true
  attr :page_repository, :map, required: true
  attr :scope, Lex.Scope, required: true

  def render(assigns) do
    ~H"""
    <div
      class="lexical-editor"
      data-testid="page-editor"
      data-save-event={Editing.save_event()}
      data-collaborator-display-name={@scope.membership.display_name}
      data-collaborator-hue={@scope.user.hue}
      data-document-id={@page.id}
      data-toolbar-target-id={toolbar_id(@page)}
      data-editable={@editable? |> to_string()}
      data-save-page-event={PageRepository.save_event()}
      data-ensure-page-event={PageRepository.ensure_event()}
      data-load-page-content-event={PageRepository.load_content_event()}
      data-pages={PageRepository.encode(@page_repository, @scope)}
      data-resolve-page-event={PageRepository.resolve_event()}
      data-restore-commit-event={Revisions.commit_restore_event()}
      data-restore-preserve-event={Revisions.preserve_event()}
      data-restore-request-event={Revisions.restore_request_event()}
      data-save-request-event={Editing.save_request_event()}
      data-space-id={@scope.space.id}
      id={"lexical-editor-#{@page.id}"}
      phx-hook="LexicalEditor"
      phx-update="ignore"
    />
    """
  end

  attr :page, Lex.Wiki.Page, required: true

  def toolbar_target(assigns) do
    ~H"""
    <div id={toolbar_id(@page)} phx-update="ignore" />
    """
  end

  defp toolbar_id(page), do: "lexical-toolbar-#{page.id}"
end
