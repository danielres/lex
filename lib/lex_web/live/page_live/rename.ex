defmodule LexWeb.PageLive.Rename do
  @moduledoc """
  Handles the rename lifecycle for PageLive resources.
  """

  use LexWeb, :live_view
  use LiveDelegate, path: [:rename]

  alias Ash.Notifier.Notification
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias LexWeb.Live.Components
  alias LexWeb.Router.Path

  def reset(socket), do: socket |> assign(:rename_form, nil)

  def can_rename?(%type{} = resource, scope) when type in [Page, Topic],
    do: Ash.can?({resource, :rename}, scope)

  def can_rename?(_resource, _scope), do: false

  def start(socket) do
    scope = socket.assigns.scope
    resource = socket.assigns.variant_data.resource

    form =
      resource
      |> AshPhoenix.Form.for_update(:rename, as: "rename", scope: scope)
      |> to_form()

    assign(socket, rename_form: form, live_action: :rename)
  end

  @impl true
  def handle_event(event, _params, socket) when event in ["cancel", "done"] do
    {:noreply, close_form(socket)}
  end

  def handle_event(
        "change",
        %{"rename" => params},
        %{assigns: %{live_action: :rename, rename_form: %Phoenix.HTML.Form{} = form}} = socket
      ) do
    form = AshPhoenix.Form.validate(form, params)
    socket = socket |> assign(rename_form: form)

    {:noreply, socket}
  end

  def handle_event(
        "save",
        %{"rename" => params},
        %{assigns: %{live_action: :rename, rename_form: %Phoenix.HTML.Form{} = form}} = socket
      ) do
    socket =
      case AshPhoenix.Form.submit(form, params: params) do
        {:ok, updated} ->
          apply_rename(socket, updated, :submit)

        {:error, form} ->
          assign(socket, :rename_form, form)
      end

    {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(
        %Notification{resource: type, action: %{name: :rename}, data: %{id: id}},
        %{assigns: %{variant_data: %{resource: %{__struct__: type, id: id}}}} = socket
      )
      when type in [Page, Topic] do
    {:noreply, refresh(socket, type, id)}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  attr :resource, :map, required: true
  attr :scope, Lex.Scope, required: true
  attr :rest, :global, include: ~w(popovertarget popovertargetaction)

  def render_button(assigns) do
    ~H"""
    <button
      :if={can_rename?(@resource, @scope)}
      type="button"
      class="clickable flex gap-3 items-center"
      data-testid="rename-start"
      phx-click={delegate_event("start")}
      {@rest}
    >
      <.icon name="hero-pencil-square-mini" /> Rename
    </button>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true
  attr :resource, :map, required: true

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :field, assigns.form[:name])

    ~H"""
    <.form
      for={@form}
      id="rename-form"
      data-testid="rename-form"
      phx-change={delegate_event("change")}
      phx-key="Escape"
      phx-submit={delegate_event("save")}
      phx-window-keydown={delegate_event("cancel")}
      tabindex="-1"
      class="space-y-2"
    >
      <input
        aria-label={label(@resource)}
        autocomplete="off"
        class={["input w-full", @field.errors != [] && "input-error"]}
        id={@field.id}
        name={@field.name}
        phx-hook="CapitalizeFirstLetter"
        value={@field.value}
        phx-mounted={JS.focus() |> JS.dispatch("focus-at-end")}
      />

      <Components.slug_preview form={@form} prefix={Path.slug_prefix(@resource)} />

      <p
        :for={{message, _options} <- @field.errors}
        class="mt-1.5 flex items-center gap-2 text-sm text-error"
      >
        <.icon name="hero-exclamation-circle" class="size-5" />
        {message}
      </p>

      <div class="flex gap-2">
        <button
          class="btn btn-ghost ml-auto"
          data-testid="rename-cancel"
          phx-click={delegate_event("cancel")}
          type="button"
        >
          Cancel
        </button>

        <button type="submit" phx-disable-with="Saving..." class="btn btn-info">
          Rename
        </button>
      </div>
    </.form>
    """
  end

  defp label(%Page{}), do: "Page name"
  defp label(%Topic{}), do: "Topic name"

  defp refresh(socket, type, id) do
    case Ash.get(type, id, scope: socket.assigns.scope) do
      {:ok, updated} -> apply_rename(socket, updated, :notification)
      {:error, _error} -> socket
    end
  end

  defp apply_rename(socket, updated, source) do
    data = socket.assigns.variant_data
    previous = data.resource
    changed? = updated.name != previous.name or updated.slug != previous.slug

    if changed? do
      socket
      |> close_form()
      |> assign(:variant_data, %{data | resource: updated})
      |> assign(:title, updated.name)
      |> assign_page(updated)
      |> Toast.put_toast(:success, "Renamed")
      |> sync_path(updated)
    else
      if source == :submit, do: close_form(socket), else: socket
    end
  end

  defp assign_page(socket, %Page{} = page), do: assign(socket, :page, page)
  defp assign_page(socket, _resource), do: socket

  defp sync_path(socket, resource) do
    live_action = socket.assigns.live_action
    page_path = socket.assigns.page_path
    scope = socket.assigns.scope
    path = Path.to(scope, resource)

    cond do
      live_action == :editing ->
        assign(socket, :pending_page_path, path)

      path == page_path ->
        socket

      live_action == :revisions ->
        number = socket.assigns.revisions.requested_number

        path =
          if number,
            do: Path.to(scope, resource, number),
            else: Path.revisions(scope, resource)

        push_patch(socket, to: path, replace: true)

      true ->
        push_patch(socket, to: path, replace: true)
    end
  end

  defp close_form(socket) do
    if socket.assigns.live_action == :rename,
      do: socket |> reset() |> assign(:live_action, :show),
      else: socket
  end
end
