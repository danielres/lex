defmodule LexWeb.ItemsLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership.Access
  alias Lex.Items, as: Catalog
  alias Lex.Items.{Item, ItemType, Presets}
  alias Lex.Scope
  alias LexWeb.ItemsLive.Items
  alias LexWeb.ItemsLive.Items.Form
  alias LexWeb.ItemsLive.Items.Index
  alias LexWeb.ItemsLive.Items.Show
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:items, Items, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    if connected?(socket), do: Catalog.subscribe(socket.assigns.scope.space.id)

    socket =
      socket
      |> delegate_mount(params, session)
      |> load_types()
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
    {:noreply, socket |> load_types() |> Items.refresh_previews()}
  end

  def handle_info(%Notification{resource: Item, data: item, action: action}, socket) do
    {:noreply, Items.sync_item(socket, action.type, item.id)}
  end

  defp load_types(socket) do
    case Catalog.list_type_schemas(socket.assigns.scope) do
      {:ok, types} ->
        assign(socket, :types, types)

      {:error, _error} ->
        socket
        |> assign_new(:types, &Presets.all/0)
        |> put_flash(:error, "Could not load item types.")
    end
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
          <:crumb>
            <span :if={@live_action == :index} class="opacity-80">Items</span>
            <.link :if={@live_action == :show} class="clickable" patch={Path.items(@scope)}>
              Items
            </.link>
          </:crumb>
          <:title>{if @live_action == :index, do: "Overview", else: @items.selected["title"]}</:title>
          <:actions :if={@mode != :view}>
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
          types={@types}
        />
      </div>
    </Layouts.app>
    """
  end

  attr :mode, :atom, required: true
  attr :scope, :map, required: true

  defp page_actions(%{mode: :list} = assigns) do
    ~H"""
    <.link
      :if={Scope.space_owner?(@scope)}
      class="btn btn-ghost btn-sm"
      navigate={Path.item_types(@scope)}
    >
      Types
    </.link>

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

  defp back_action(:edit_item), do: {"Cancel", "items:form:cancel"}
  defp back_action(_mode), do: {"Back to Items", "back"}
end
