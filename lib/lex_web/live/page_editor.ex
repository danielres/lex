defmodule LexWeb.Live.PageEditor do
  use LexWeb, :html

  alias __MODULE__, as: This
  alias LexWeb.Live.Revisions
  alias LexWeb.Live.PageRepository

  def transition(socket, next), do: This.Editing.transition(socket, next)

  def start_editing(socket, prepare_page), do: This.Editing.start_editing(socket, prepare_page)

  attr :active?, :boolean, required: true
  attr :saving?, :boolean, required: true

  def render_button(assigns), do: This.Editing.button_toggle(assigns)

  def done_event(:show), do: nil
  def done_event(:editing), do: "editing:done"
  def done_event(:revisions), do: "revisions:done"
  def done_event(_live_action), do: "close_dialog"

  attr :can_edit?, :boolean, required: true
  attr :class, :string, default: nil
  attr :edit_embeds?, :boolean, default: true
  attr :live_action, :atom, required: true
  attr :page, Lex.Wiki.Page, required: true
  attr :page_repository, :map, required: true
  attr :revisions, :map, required: true
  attr :saving?, :boolean, required: true
  attr :scope, Lex.Scope, required: true

  def content(assigns) do
    editable? = assigns.can_edit? && assigns.live_action == :editing && !assigns.saving?
    assigns = assigns |> assign(editable?: editable?)

    ~H"""
    <div
      class={["stacked", @class]}
      data-item-preview-event={This.Items.preview_event()}
      data-item-show-event={This.Items.show_event()}
      id={"editor-items-#{@page.id}"}
      phx-hook="EditorItems"
    >
      <section
        class={["flex min-w-0 flex-col", @live_action == :revisions && "invisible"]}
        id="current-page-editor"
        inert={@live_action == :revisions}
      >
        <.render
          edit_embeds?={@edit_embeds?}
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

  attr :edit_embeds?, :boolean, default: true
  attr :editable?, :boolean, required: true
  attr :page, Lex.Wiki.Page, required: true
  attr :page_repository, :map, required: true
  attr :scope, Lex.Scope, required: true

  def render(assigns) do
    ~H"""
    <div
      class="lexical-editor"
      data-testid="page-editor"
      data-save-event={This.Editing.save_event()}
      data-collaborator-display-name={@scope.membership.display_name}
      data-collaborator-hue={@scope.user.hue}
      data-document-id={@page.id}
      data-toolbar-target-id={toolbar_id(@page)}
      data-editable={@editable? |> to_string()}
      data-save-page-event={@edit_embeds? && PageRepository.save_event()}
      data-ensure-page-event={PageRepository.ensure_event()}
      data-load-page-content-event={PageRepository.load_content_event()}
      data-pages={PageRepository.encode(@page_repository, @scope)}
      data-resolve-page-event={PageRepository.resolve_event()}
      data-save-restored-event={Revisions.save_restored_event()}
      data-restore-preserve-event={Revisions.preserve_event()}
      data-restore-started-event={Revisions.restore_started_event()}
      data-save-request-event={This.Editing.save_request_event()}
      data-space-id={@scope.space.id}
      id={"lexical-editor-#{@page.id}"}
      data-item-picker-event={This.Items.open_event()}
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
