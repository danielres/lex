defmodule LexWeb.Live.PageEditor do
  use LexWeb, :html

  alias LexWeb.Live.PageEditor.Editing
  alias LexWeb.PageLive.PageRepository
  alias LexWeb.PageLive.Revisions

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageDocument

  def configure(socket, prepare_page, on_saved),
    do: Editing.configure(socket, prepare_page, on_saved)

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

  def refresh_description(socket, owner, notification) do
    page = socket.assigns.page

    case notification do
      %Notification{
        resource: Page,
        action: %{name: :create_topic_description},
        data: %Page{topic_id: id}
      }
      when is_struct(owner, Topic) and owner.id == id ->
        socket |> load_description(owner)

      %Notification{
        resource: Page,
        action: %{name: :create_member_description},
        data: %Page{membership_id: id}
      }
      when is_struct(owner, Membership) and owner.id == id ->
        socket |> load_description(owner)

      %Notification{
        resource: PageDocument,
        action: %{name: :save},
        data: %{page_id: id, document_key: "main"}
      }
      when page.id == id ->
        socket |> refresh_content()

      _ ->
        socket
    end
  end

  attr :page, Lex.Wiki.Page, required: true
  attr :page_repository, :map, required: true
  attr :revisions, :map, required: true
  attr :scope, Lex.Scope, required: true

  def render_revision(assigns) do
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
