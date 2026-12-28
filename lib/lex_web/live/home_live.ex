defmodule LexWeb.HomeLive do
  use LexWeb, :live_view
  use LiveDelegate

  alias Lex.Access.Telegram.Sync
  alias Lex.Access.Changes
  alias Lex.Accounts.Membership
  alias Lex.Accounts.Space
  alias LexWeb.Router.Path
  alias LexWeb.UI

  delegate(:ui, UI)

  @refresh_cooldown :timer.seconds(30)

  @impl true
  def mount(params, session, socket) do
    socket = socket |> delegate_mount(params, session)
    scope = socket.assigns.scope

    if connected?(socket) do
      Changes.subscribe(scope)
      Membership.subscribe_access(scope)
    end

    space_form = scope |> space_form()
    telegram? = not is_nil(Sync.identity(scope.user.id))

    socket =
      socket
      |> assign(:creating_space?, false)
      |> assign(:telegram?, telegram?)
      |> assign(:refresh_queued?, false)
      |> reload_spaces()
      |> assign(:space_form, space_form)

    {:ok, socket}
  end

  @impl true
  def handle_info({Changes, _space_ids}, socket), do: {:noreply, reload_spaces(socket)}

  def handle_info(%Ash.Notifier.Notification{resource: Membership}, socket),
    do: {:noreply, reload_spaces(socket)}

  def handle_info(:enable_refresh, socket),
    do: {:noreply, assign(socket, :refresh_queued?, false)}

  defp reload_spaces(socket) do
    scope = socket.assigns.scope
    user = Ash.load!(scope.user, [memberships: :space], scope: scope)
    assign(socket, :memberships, user.memberships)
  end

  @impl true
  def handle_event("refresh_access", _params, socket) do
    %{telegram?: linked?, refresh_queued?: queued?} = socket.assigns

    if linked? and not queued? do
      user = socket.assigns.scope.user
      :ok = Sync.refresh_user(user.id)
      Process.send_after(self(), :enable_refresh, @refresh_cooldown)

      socket =
        socket
        |> assign(:refresh_queued?, true)
        |> reload_spaces()

      {:noreply, socket}
    else
      {:noreply, socket}
    end
  end

  def handle_event("show_space_form", _params, socket) do
    socket = socket |> assign(creating_space?: true)

    {:noreply, socket}
  end

  def handle_event("cancel_space_creation", _params, socket) do
    scope = socket.assigns.scope
    space_form = scope |> space_form()

    socket =
      socket
      |> assign(:creating_space?, false)
      |> assign(:space_form, space_form)

    {:noreply, socket}
  end

  def handle_event("validate_space", %{"space" => params}, socket) do
    form = AshPhoenix.Form.validate(socket.assigns.space_form, params)

    socket = socket |> assign(space_form: form)

    {:noreply, socket}
  end

  def handle_event("create_space", %{"space" => params}, socket) do
    case AshPhoenix.Form.submit(socket.assigns.space_form, params: params) do
      {:ok, space} ->
        scope = %{socket.assigns.scope | space: space}

        socket =
          socket
          |> push_navigate(to: Path.onboarding(scope))

        {:noreply, socket}

      {:error, form} ->
        socket = socket |> assign(space_form: form)

        {:noreply, socket}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class={[
      "min-h-svh",
      "flex items-center justify-center"
    ]}>
      <div class="w-full max-w-md">
        <.list_spaces
          :if={!@creating_space?}
          memberships={@memberships}
          refresh_queued?={@refresh_queued?}
          telegram?={@telegram?}
        />

        <.creation_form
          :if={@creating_space?}
          space_form={@space_form}
        />
      </div>
    </div>
    """
  end

  defp creation_form(assigns) do
    ~H"""
    <.form
      for={@space_form}
      id="space-creation-form"
      class="space-y-3"
      data-testid="space-creation-form"
      phx-change="validate_space"
      phx-submit="create_space"
    >
      <.input
        autocomplete="off"
        field={@space_form[:name]}
        placeholder="Name"
        phx-hook="CapitalizeFirstLetter"
      />
      <.input field={@space_form[:description]} placeholder="Description" type="textarea" />

      <div class="flex justify-between">
        <button
          class="btn btn-ghost hover:btn-neutral"
          data-testid="cancel-space-creation"
          phx-click="cancel_space_creation"
          type="button"
        >
          Cancel
        </button>
        <button
          class="btn btn-info"
          type="submit"
        >
          <span>Create space</span>
        </button>
      </div>
    </.form>
    """
  end

  defp list_spaces(assigns) do
    grid_item_class = [
      "clickable",
      "p-4",
      "block",
      "aspect-square",
      "bg-base-100 rounded"
    ]

    assigns = assigns |> assign(grid_item_class: grid_item_class)

    ~H"""
    <div class="p-4">
      <div class="flex items-center gap-2 border-b border-base-content/30 pb-2 mb-4">
        <h1 class="text-xl font-semibold">Your spaces</h1>
        <Layouts.action_button
          :if={@telegram?}
          class="phx-click-loading:[&>span]:animate-spin"
          data-testid="refresh-access"
          disabled={@refresh_queued?}
          icon="hero-arrow-path-micro"
          phx-click="refresh_access"
          title="Refresh access"
        />
        <.link class="clickable ml-auto" navigate={Path.account()} data-testid="account">Account</.link>
      </div>
      <p :if={@refresh_queued?} role="status" class="mb-4 text-sm opacity-70">
        Telegram access check queued. New spaces will appear here automatically.
      </p>

      <div class="autogrid gap-4 [--autogrid-min:8rem]">
        <.link
          :for={membership <- @memberships}
          navigate={Path.to(membership.space)}
          data-testid="space"
          class={[
            @grid_item_class,
            "font-semibold",
            "leading-tight"
          ]}
        >
          <span>{membership.space.name}</span>
          <span
            :if={membership.status == :invited}
            class="mt-2 block text-xs font-normal text-base-content/60"
          >
            Choose a display name
          </span>
        </.link>

        <button
          type="button"
          phx-click="show_space_form"
          data-testid="show-space-form"
          class={[
            @grid_item_class,
            "hover:bg-info",
            "cursor-pointer"
          ]}
        >
          <.icon name="hero-plus-micro" class="size-6" />
        </button>
      </div>
    </div>
    """
  end

  defp space_form(scope) do
    Space
    |> AshPhoenix.Form.for_create(:create, as: "space", scope: scope)
    |> to_form()
  end
end
