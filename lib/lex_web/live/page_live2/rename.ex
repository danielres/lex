defmodule LexWeb.PageLive2.Rename do
  use LexWeb, :live_view
  use LiveDelegate, path: [:rename]

  alias Ash.Notifier.Notification
  alias LexWeb.Components.ResourceInfo
  alias LexWeb.Live.Components

  def reset(socket), do: socket |> delegate_assign(%{form: nil})

  def start(socket, resource) do
    form =
      resource
      |> AshPhoenix.Form.for_update(:rename, as: "rename", scope: socket.assigns.scope)
      |> to_form()

    socket
    |> delegate_assign(:form, form)
    |> assign(:live_action, :rename)
  end

  @impl true
  def handle_event("cancel", _params, %{assigns: %{live_action: :rename}} = socket) do
    socket = socket |> reset() |> assign(:live_action, :info)

    {:noreply, socket}
  end

  def handle_event("done", _params, %{assigns: %{live_action: :rename}} = socket) do
    socket = socket |> reset() |> assign(:live_action, :show)

    {:noreply, socket}
  end

  def handle_event("change", %{"rename" => params}, %{assigns: %{live_action: :rename}} = socket) do
    form = AshPhoenix.Form.validate(socket.assigns.rename.form, params)
    socket = socket |> delegate_assign(:form, form)

    {:noreply, socket}
  end

  def handle_event("save", %{"rename" => params}, %{assigns: %{live_action: :rename}} = socket) do
    form = socket.assigns.rename.form

    case AshPhoenix.Form.submit(form, params: params) do
      {:ok, updated} ->
        socket =
          if updated.name == form.data.name && updated.slug == form.data.slug do
            socket |> reset() |> assign(:live_action, :show)
          else
            socket
          end

        {:noreply, socket}

      {:error, form} ->
        socket = socket |> delegate_assign(:form, form)

        {:noreply, socket}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  def refresh(
        socket,
        previous,
        %Notification{resource: resource, action: %{name: :rename}, data: %{id: id}},
        label,
        update
      )
      when previous.__struct__ == resource and previous.id == id do
    case Ash.get(resource, id, scope: socket.assigns.scope) do
      {:ok, updated} when updated.name != previous.name or updated.slug != previous.slug ->
        socket
        |> apply_change(previous, updated, label)
        |> update.(updated)

      _ ->
        socket
    end
  end

  def refresh(socket, _previous, _notification, _label, _update), do: socket

  attr :can_rename?, :boolean, required: true
  attr :form, Phoenix.HTML.Form, default: nil
  attr :label, :string, required: true
  attr :path, :string, required: true
  slot :inner_block, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <%= if @form do %>
      <.render_form form={@form} label={@label} path={@path} />
    <% else %>
      <ResourceInfo.container>
        <div class="flex items-center gap-2">
          <ResourceInfo.path_preview path={@path} />
          <.start_button :if={@can_rename?} label={"Edit #{String.downcase(@label)}"} />
        </div>
        {render_slot(@inner_block)}
      </ResourceInfo.container>
    <% end %>
    """
  end

  attr :label, :string, required: true

  defp start_button(assigns) do
    ~H"""
    <button
      aria-label={@label}
      class="clickable"
      data-testid="rename-start"
      phx-click={"variant:" <> delegate_event("start")}
      type="button"
    >
      <.icon name="hero-pencil-micro" />
    </button>
    """
  end

  attr :form, Phoenix.HTML.Form, required: true
  attr :label, :string, required: true
  attr :path, :string, required: true

  defp render_form(assigns) do
    [_, _space, relative_path] = String.split(assigns.path, "/", parts: 3)
    path_prefix = "/" <> Elixir.Path.dirname(relative_path) <> "/"

    assigns =
      assigns
      |> assign(:field, assigns.form[:name])
      |> assign(:path_prefix, path_prefix)

    ~H"""
    <.form
      for={@form}
      id="rename-form"
      data-testid="rename-form"
      phx-change={"variant:" <> delegate_event("change")}
      phx-key="Escape"
      phx-submit={"variant:" <> delegate_event("save")}
      phx-window-keydown={"variant:" <> delegate_event("cancel")}
      tabindex="-1"
      class="space-y-2"
    >
      <input
        aria-label={@label}
        autocomplete="off"
        class={["input input-lg w-full", @field.errors != [] && "input-error"]}
        id={@field.id}
        name={@field.name}
        phx-hook="CapitalizeFirstLetter"
        value={@field.value}
        phx-mounted={JS.focus() |> JS.dispatch("focus-at-end")}
      />

      <Components.slug_preview form={@form} prefix={@path_prefix} />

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
          phx-click={"variant:" <> delegate_event("cancel")}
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

  defp apply_change(socket, previous, updated, label) do
    socket =
      if socket.assigns.live_action == :rename do
        socket |> reset() |> assign(:live_action, :show)
      else
        socket
      end

    if previous.name != updated.name do
      Toast.put_toast(
        socket,
        :info,
        ~s(#{label} "#{previous.name}" was renamed to "#{updated.name}")
      )
    else
      socket
    end
  end
end
