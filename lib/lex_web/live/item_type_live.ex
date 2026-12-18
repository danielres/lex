defmodule LexWeb.ItemTypeLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias __MODULE__, as: This
  alias Ash.Notifier.Notification
  alias Lex.Items
  alias Lex.Scope
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:ui, UI)

  @impl true
  def mount(%{"type_id" => id} = params, session, socket) do
    scope = socket.assigns.scope

    if Scope.space_owner?(scope) do
      if connected?(socket), do: Items.subscribe(scope.space.id)

      socket = socket |> delegate_mount(params, session) |> assign(:form, nil) |> load_schema(id)
      {:ok, socket}
    else
      {:ok, redirect(socket, to: Path.items(scope))}
    end
  end

  @impl true
  def handle_info(
        %Notification{resource: Items.Type, data: %{id: id}},
        %{assigns: %{type_schema: %{"id" => id}}} = socket
      ) do
    {:noreply, load_schema(socket, id)}
  end

  def handle_info(%Notification{}, socket), do: {:noreply, socket}

  @impl true
  def handle_event("edit-type", _params, %{assigns: %{form: nil}} = socket) do
    schema = socket.assigns.type_schema
    scope = socket.assigns.scope

    with true <- custom_type?(schema),
         {:ok, %Items.Type{} = type} <- Items.get_type(schema["id"], scope: scope) do
      form = %{type: type, json: Items.Schema.to_json(type.schema), error: nil}
      socket = socket |> assign(form: form)

      {:noreply, socket}
    else
      false -> {:noreply, socket}
      _unavailable -> {:noreply, Toast.put_toast(socket, :error, "Could not load item type.")}
    end
  end

  def handle_event("cancel", _params, socket), do: {:noreply, assign(socket, :form, nil)}

  def handle_event(
        "save-type",
        %{"type" => %{"json" => json}},
        %{assigns: %{form: %{} = form, scope: scope}} = socket
      )
      when is_binary(json) do
    with {:ok, schema} <- Items.Schema.decode(json),
         {:ok, updated} <- Ash.update(form.type, %{schema: schema}, scope: scope) do
      socket =
        socket
        |> assign(form: nil)
        |> assign(type_schema: Items.Type.to_schema(updated))

      {:noreply, socket}
    else
      {:error, %Ash.Error.Invalid{errors: [%Ash.Error.Changes.StaleRecord{} | _]}} ->
        message =
          "This schema has changed. Copy your edits, then reopen the editor for the latest version."

        socket =
          socket
          |> assign(:form, %{form | json: json, error: nil})
          |> Toast.put_toast(:error, message)

        {:noreply, socket}

      {:error, error} ->
        message = if is_binary(error), do: error, else: Exception.message(error)

        socket =
          socket
          |> assign(form: %{form | json: json, error: message})

        {:noreply, socket}
    end
  end

  def handle_event(event, _params, socket) when event in ~w(edit-type save-type),
    do: {:noreply, socket}

  defp custom_type?(%{"id" => id}), do: is_nil(Items.Schema.Presets.fetch(id))

  defp load_schema(socket, id) do
    scope = socket.assigns.scope

    case Items.schema(id, scope: scope) do
      {:ok, %{} = schema} ->
        assign(socket, :type_schema, schema)

      _unavailable ->
        socket
        |> put_flash(:error, "Item type not found.")
        |> push_navigate(to: Path.item_types(scope), replace: true)
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app active="items" flash={@flash} scope={@scope} socket={@socket} ui={@ui}>
      <:page_head>
        <Layouts.page_head done_event={if @form, do: "cancel"}>
          <:crumb><.link class="clickable" navigate={Path.items(@scope)}>Items</.link></:crumb>
          <:crumb>
            <.link
              class="clickable"
              data-testid="back-to-item-types"
              navigate={Path.item_types(@scope)}
            >
              Types
            </.link>
          </:crumb>
          <:title>{@type_schema["name"]}</:title>
          <:actions :if={is_nil(@form)}>
            <.action_buttons can_edit?={custom_type?(@type_schema)} />
          </:actions>
        </Layouts.page_head>
      </:page_head>

      <section :if={is_nil(@form)} class="max-w-2xl space-y-3" data-testid="item-type-detail">
        <h2 class="text-xl font-semibold">{@type_schema["name"]}</h2>
        <pre class="overflow-x-auto rounded bg-base-200 p-3 text-sm"><code>{Items.Schema.to_json(@type_schema)}</code></pre>
      </section>
      <This.Editor.render :if={@form} class="max-w-2xl space-y-3" form={@form} heading="Edit type" />
    </Layouts.app>
    """
  end

  attr :can_edit?, :boolean, required: true

  defp action_buttons(assigns) do
    ~H"""
    <Layouts.action_button
      :if={@can_edit?}
      icon="hero-pencil-mini"
      data-testid="item-type-edit"
      phx-click="edit-type"
      title="Edit type"
    />
    """
  end
end
