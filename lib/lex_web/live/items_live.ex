defmodule LexWeb.ItemsLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership.Access
  alias Lex.Items, as: Catalog
  alias Lex.Items.{Item, ItemType}
  alias Lex.Scope
  alias LexWeb.ItemsLive.Items
  alias LexWeb.ItemsLive.Items.Form
  alias LexWeb.ItemsLive.Items.Index
  alias LexWeb.ItemsLive.Items.Show
  alias LexWeb.ItemsLive.Types
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:items, Items, info: false)
  delegate(:types, Types, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    if connected?(socket), do: Catalog.subscribe(socket.assigns.scope.space.id)

    socket =
      socket
      |> delegate_mount(params, session)
      |> Types.load()
      |> Items.refresh_previews()

    {:ok, socket}
  end

  @impl true
  def handle_params(_params, _uri, %{assigns: %{live_action: :index}} = socket) do
    {:noreply, show_index(socket)}
  end

  def handle_params(%{"id" => id}, _uri, socket) do
    {:noreply, socket |> Form.close() |> Items.open(id)}
  end

  @impl true
  def handle_event("back", _params, %{assigns: %{live_action: :index}} = socket) do
    {:noreply, show_index(socket)}
  end

  @impl true
  def handle_info(%Notification{resource: ItemType}, socket) do
    {:noreply, socket |> Types.load() |> Items.refresh_previews()}
  end

  def handle_info(%Notification{resource: Item, data: item, action: action}, socket) do
    {:noreply, Items.sync_item(socket, action.type, item.id)}
  end

  defp show_index(socket), do: socket |> Form.close() |> Items.deselect() |> assign(:mode, :list)

  @impl true
  def handle_async(:data_fetcher_lookup, result, socket),
    do: {:noreply, Form.finish_lookup(socket, result)}

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app active="items" flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <:page_head>
        <Layouts.page_head>
          <:title>Items</:title>
          <:actions>
            <.page_actions mode={@mode} scope={@scope} />
          </:actions>
        </Layouts.page_head>
      </:page_head>

      <div id="items-page" phx-hook="Items">
        <Index.render
          class={@mode != :list && "hidden"}
          scope={@scope}
          empty?={MapSet.size(@items.preview_ids) == 0}
          item_stream={@streams.items}
          types={@types}
        />

        <Show.render
          :if={@mode == :view}
          class="max-w-xl"
          can_author?={Access.can?(@scope, :author_shared_content)}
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
  attr :scope, :map, required: true

  defp page_actions(%{mode: :list} = assigns) do
    ~H"""
    <button
      :if={Scope.space_owner?(@scope)}
      class="btn btn-ghost btn-sm"
      phx-click="types:manage"
      type="button"
    >
      Types
    </button>

    <button
      :if={Access.can?(@scope, :author_shared_content)}
      class="btn btn-sm"
      phx-click="items:form:add"
      type="button"
    >
      Add item
    </button>
    """
  end

  defp page_actions(%{mode: :view} = assigns) do
    ~H"""
    <.link patch={Path.items(@scope)} class="btn btn-ghost btn-sm">Back to Items</.link>
    """
  end

  defp page_actions(%{mode: mode} = assigns) do
    {label, event} = back_action(mode)

    assigns =
      assigns
      |> assign(label: label)
      |> assign(event: event)

    ~H"""
    <button class="btn btn-ghost btn-sm" phx-click={@event} type="button">{@label}</button>
    """
  end

  defp back_action(mode) when mode in [:type_form, :type_view],
    do: {"Back to Types", "types:manage"}

  defp back_action(:edit_item), do: {"Cancel", "items:form:cancel"}
  defp back_action(_mode), do: {"Back to Items", "back"}
end
