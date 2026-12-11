defmodule LexWeb.LibraryLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Lex.Scope
  alias LexWeb.LibraryLive.Items
  alias LexWeb.LibraryLive.Items.Form
  alias LexWeb.LibraryLive.Items.Index
  alias LexWeb.LibraryLive.Items.Show
  alias LexWeb.LibraryLive.Types
  alias LexWeb.UI

  delegate(:items, Items, info: false)
  delegate(:types, Types, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    socket =
      socket
      |> delegate_mount(params, session)
      |> assign(ready?: false, mode: :list, storage_error?: false)

    {:ok, socket}
  end

  @impl true
  def handle_event("library:restore", snapshot, %{assigns: %{ready?: false}} = socket)
      when is_map(snapshot) do
    {:noreply,
     socket
     |> Types.restore(snapshot["types"])
     |> Items.restore(snapshot["items"])
     |> assign(ready?: true)}
  end

  def handle_event("library:restore", _snapshot, socket), do: {:noreply, socket}

  def handle_event("library:storage-error", _params, socket) do
    {:noreply, assign(socket, storage_error?: true)}
  end

  def handle_event("back", _params, socket) do
    {:noreply, socket |> Form.close() |> Items.deselect() |> assign(mode: :list)}
  end

  @impl true
  def handle_info(:library_type_updated, socket), do: {:noreply, Items.refresh_previews(socket)}

  @impl true
  def handle_async(:youtube_lookup, result, socket),
    do: {:noreply, Form.finish_lookup(socket, result)}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app active="library" flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <:page_head>
        <Layouts.page_head>
          <:title>Library</:title>
          <:actions>
            <.page_actions mode={@mode} ready?={@ready?} scope={@scope} />
          </:actions>
        </Layouts.page_head>
      </:page_head>

      <div id="library" phx-hook="Library" data-space-id={@scope.space.id}>
        <p :if={@storage_error?} role="alert" class="mb-3 text-error">
          Browser storage is unavailable. Changes may be lost when you leave this page.
        </p>

        <Index.render
          class={@mode != :list && "hidden"}
          ready?={@ready?}
          empty?={@items.records == []}
          item_stream={@streams.items}
          types={@types}
        />

        <Show.render
          :if={@mode == :view}
          class="max-w-xl"
          item={@items.selected}
          types={@types}
        />

        <Form.render
          :if={@mode in [:add_item, :edit_item]}
          class="max-w-xl space-y-3"
          form={@items.form}
          mode={@mode}
          types={Types.all(@types)}
        />

        <Types.index :if={@mode == :types} class="max-w-2xl space-y-3" types={@types} />
        <Types.show :if={@mode == :type_view} class="max-w-2xl space-y-3" types={@types} />
        <Types.editor :if={@mode == :type_form} class="max-w-2xl space-y-3" types={@types} />
      </div>
    </Layouts.app>
    """
  end

  attr :mode, :atom, required: true
  attr :ready?, :boolean, required: true
  attr :scope, :map, required: true

  defp page_actions(%{mode: :list} = assigns) do
    ~H"""
    <button
      :if={Scope.space_owner?(@scope)}
      class="btn btn-ghost btn-sm"
      disabled={!@ready?}
      phx-click="types:manage"
      type="button"
    >
      Types
    </button>

    <button
      class="btn btn-sm"
      disabled={!@ready?}
      phx-click="items:form:add"
      type="button"
    >
      Add item
    </button>
    """
  end

  defp page_actions(%{mode: mode} = assigns) do
    {label, event} = back_action(mode)
    assigns = assign(assigns, label: label, event: event)

    ~H"""
    <button class="btn btn-ghost btn-sm" phx-click={@event} type="button">{@label}</button>
    """
  end

  defp back_action(mode) when mode in [:type_form, :type_view],
    do: {"Back to Types", "types:manage"}

  defp back_action(:edit_item), do: {"Cancel", "items:form:cancel"}
  defp back_action(_mode), do: {"Back to Library", "back"}
end
