defmodule LexWeb.ItemsLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias __MODULE__, as: This
  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership.Access
  alias Lex.Items
  alias Lex.Scope
  alias Lex.Topics.Topic
  alias LexWeb.Live.Tagging.Relevancy
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:index, This.Index, events: false, info: false)
  delegate(:form, This.Form, info: false)
  delegate(:relevancy, Relevancy, info: :all)
  delegate(:types, This.Types, events: false, info: false)
  delegate(:ui, UI)

  @impl true
  def mount(params, session, socket) do
    if connected?(socket) do
      scope = socket.assigns.scope
      Items.subscribe(scope.space.id)
      Topic.subscribe(scope)
    end

    {:ok, delegate_mount(socket, params, session)}
  end

  @impl true
  def handle_params(params, _uri, %{assigns: %{live_action: :index}} = socket) do
    socket = if socket.assigns[:mode] == :add_item, do: socket, else: reset(socket)
    {:noreply, This.Index.filter(socket, params["filter"])}
  end

  def handle_params(%{"id" => id}, _uri, socket) do
    {:noreply, socket |> reset() |> This.Index.ensure_loaded() |> open(id)}
  end

  @impl true
  def handle_event("reset", _params, %{assigns: %{live_action: :index}} = socket) do
    {:noreply, reset(socket)}
  end

  def handle_event("add", _params, %{assigns: %{mode: :list}} = socket) do
    types = This.Types.listed(socket.assigns.types, socket.assigns.visibility)

    if types != [] and Access.can?(socket.assigns.scope, :author_shared_content) do
      type = Items.find_type_schema(types, socket.assigns.index.filter_key)
      socket = socket |> assign(:mode, :add_item) |> This.Form.open(type, nil)
      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_event("edit", _params, %{assigns: %{mode: :view}} = socket) do
    if Access.can?(socket.assigns.scope, :author_shared_content) do
      item = to_entry(socket.assigns.item)
      type = This.Types.for_item(socket.assigns.types, item)

      socket =
        socket
        |> Relevancy.reset()
        |> assign(:mode, :edit_item)
        |> This.Form.open(type, item)

      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_event("cancel", _params, %{assigns: %{mode: :edit_item}} = socket) do
    {:noreply, socket |> This.Form.reset() |> open(socket.assigns.item.id)}
  end

  def handle_event(event, _params, socket) when event in ~w(add edit cancel reset),
    do: {:noreply, socket}

  @impl true
  def handle_info(%Notification{resource: Items.TypeVisibility}, socket),
    do: {:noreply, This.Types.load_visibility(socket)}

  def handle_info(%Notification{resource: Items.Type}, socket) do
    previous_types = socket.assigns.types

    socket =
      socket
      |> This.Types.load()
      |> This.Form.refresh_type()
      |> This.Index.refresh_previews(previous_types)

    {:noreply, socket}
  end

  def handle_info(
        %Notification{resource: Items.Item, action: %{type: :destroy}, data: %{id: id}},
        socket
      ) do
    {:noreply, deleted(socket, id)}
  end

  def handle_info(%Notification{resource: Items.Item, data: %{id: id}}, socket) do
    case fetch_item(socket, id) do
      {:ok, %Items.Item{} = item} ->
        socket = socket |> This.Index.upsert(item) |> refresh_selected(item)
        {:noreply, socket}

      _unavailable ->
        {:noreply, socket}
    end
  end

  @impl true
  def handle_async(:data_fetcher_lookup, result, socket),
    do: {:noreply, This.Form.finish_lookup(socket, result)}

  defp reset(socket) do
    socket
    |> This.Form.reset()
    |> Relevancy.reset()
    |> assign(mode: :list, item: nil)
  end

  defp fetch_item(socket, id) do
    Ash.get(Items.Item, id, scope: socket.assigns.scope, not_found_error?: false)
  end

  defp open(socket, id) do
    case fetch_item(socket, id) do
      {:ok, %Items.Item{} = item} ->
        show_item(socket, item)

      _unavailable ->
        socket
        |> put_flash(:error, "Item not found.")
        |> push_navigate(to: This.Index.path(socket.assigns), replace: true)
    end
  end

  defp show_item(socket, item) do
    socket
    |> assign(item: item, mode: :view)
    |> Relevancy.open(item)
  end

  def deleted(socket, id) do
    socket = This.Index.remove(socket, id)

    if match?(%{id: ^id}, socket.assigns.item),
      do: push_patch(socket, to: This.Index.path(socket.assigns), replace: true),
      else: socket
  end

  defp refresh_selected(%{assigns: %{mode: :view, item: %{id: id}}} = socket, %{id: id} = item),
    do: assign(socket, :item, item)

  defp refresh_selected(socket, _item), do: socket

  def saved(socket, item) do
    if socket.assigns.item do
      socket |> This.Form.reset() |> show_item(item)
    else
      push_patch(socket, to: Path.item(socket.assigns.scope, item.id))
    end
  end

  def to_entry(nil), do: nil

  def to_entry(item) do
    %{
      "id" => item.id,
      "type_id" => Items.Item.type_key(item),
      "title" => item.title,
      "fields" => item.fields
    }
  end

  @impl true
  def render(assigns) do
    selected = to_entry(assigns.item)

    selected_type =
      if assigns.mode == :edit_item,
        do: assigns.form.type,
        else: This.Types.for_item(assigns.types, selected)

    assigns =
      assigns
      |> assign(:can_author?, Access.can?(assigns.scope, :author_shared_content))
      |> assign(:index_path, This.Index.path(assigns))
      |> assign(:listed_types, This.Types.listed(assigns.types, assigns.visibility))
      |> assign(:selected, selected)
      |> assign(:selected_type, selected_type)

    ~H"""
    <Layouts.app active="items" flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <:page_head>
        <Layouts.page_head done_event={done_event(@mode)}>
          <:crumb>
            <span :if={@live_action == :index} class="opacity-80">Items</span>
            <.link
              :if={@live_action == :show}
              class="clickable"
              data-testid="items-return"
              patch={@index_path}
            >
              Items
            </.link>
          </:crumb>
          <:title>
            {page_title(@mode, @selected)}
            <This.Components.type_name
              :if={@selected_type}
              name={@selected_type["name"]}
              class="ml-2"
            />
          </:title>
          <:actions>
            <Relevancy.render_button :if={@mode == :view} data={@relevancy} class="ml-auto" />
            <.action_buttons
              listed_types={@listed_types}
              can_author?={@can_author?}
              mode={@mode}
              scope={@scope}
            />
          </:actions>
        </Layouts.page_head>
      </:page_head>

      <:page_extras :if={@mode == :view}>
        <Relevancy.render data={@relevancy} scope={@scope} />
      </:page_extras>

      <This.Components.type_buttons
        :if={@mode in [:list, :add_item] or @form.choosing_type?}
        class={[
          "flex gap-2 pb-3",
          if(@mode == :list, do: "sm:flex-wrap max-sm:overflow-x-auto", else: "flex-wrap")
        ]}
        on_select={if @mode != :list, do: This.Form.choose_type_event()}
        options={
          if @mode == :list,
            do: This.Index.filters(@index, @types, @scope),
            else: This.Form.type_options(@form, @listed_types, This.Index.type_counts(@index))
        }
      />

      <This.Index.render
        class={@mode != :list && "hidden"}
        scope={@scope}
        index={@index}
        item_stream={@streams.items}
        types={@types}
      />

      <This.Show.render
        :if={@mode == :view}
        item={@selected}
        type={@selected_type}
      />

      <This.Form.render
        :if={@mode in [:add_item, :edit_item]}
        can_author?={@can_author?}
        class="space-y-3"
        form={@form}
        mode={@mode}
        types={@listed_types}
      />
    </Layouts.app>
    """
  end

  attr :listed_types, :list, required: true
  attr :can_author?, :boolean, required: true
  attr :mode, :atom, required: true
  attr :scope, :map, required: true

  defp action_buttons(%{mode: :list} = assigns) do
    ~H"""
    <Layouts.action_button
      :if={Scope.space_owner?(@scope)}
      icon="hero-cog-6-tooth"
      navigate={Path.item_types(@scope)}
      title="Types"
    />
    <Layouts.action_button
      :if={@can_author? and @listed_types != []}
      icon="hero-plus-micro"
      phx-click="add"
      title="Add item"
    />
    """
  end

  defp action_buttons(%{mode: :view} = assigns) do
    ~H"""
    <Layouts.action_button
      :if={@can_author?}
      icon="hero-pencil-mini"
      data-testid="item-edit"
      phx-click="edit"
      title="Edit item"
    />
    """
  end

  defp page_title(:list, _item), do: "Overview"
  defp page_title(:add_item, _item), do: "Add item"
  defp page_title(_mode, %{"title" => title}), do: title

  defp done_event(:add_item), do: "reset"
  defp done_event(:edit_item), do: "cancel"
  defp done_event(_mode), do: nil
end
