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

  @refresh_cooldown :timer.seconds(10)

  @impl true
  def mount(params, session, socket) do
    socket = socket |> delegate_mount(params, session)
    scope = socket.assigns.scope

    if connected?(socket) do
      Changes.subscribe(scope)
      Membership.subscribe_access(scope)
    end

    space_form = scope |> space_form()

    can_refresh_access? =
      Lex.ProviderConfig.telegram_auth_enabled?() and not is_nil(Sync.identity(scope.user.id))

    socket =
      socket
      |> assign(:creating_space?, false)
      |> assign(:can_refresh_access?, can_refresh_access?)
      |> assign(:refresh_on_cooldown?, false)
      |> reload_spaces()
      |> assign(:space_form, space_form)

    {:ok, socket}
  end

  @impl true
  def handle_info({Changes, _space_ids}, socket), do: {:noreply, reload_spaces(socket)}

  def handle_info(%Ash.Notifier.Notification{resource: Membership}, socket),
    do: {:noreply, reload_spaces(socket)}

  def handle_info(:enable_refresh, socket),
    do: {:noreply, assign(socket, :refresh_on_cooldown?, false)}

  defp reload_spaces(socket) do
    scope = socket.assigns.scope
    assign(socket, :spaces, Lex.Access.Account.available_spaces(scope))
  end

  @impl true
  def handle_event("refresh_access", _params, socket) do
    can_refresh_access? = socket.assigns.can_refresh_access?
    on_cooldown? = socket.assigns.refresh_on_cooldown?

    if can_refresh_access? and not on_cooldown? do
      user = socket.assigns.scope.user
      :ok = Sync.refresh_user(user.id)
      Process.send_after(self(), :enable_refresh, @refresh_cooldown)

      socket =
        socket
        |> assign(:refresh_on_cooldown?, true)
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
          spaces={@spaces}
          refresh_on_cooldown?={@refresh_on_cooldown?}
          can_refresh_access?={@can_refresh_access?}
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

    assigns =
      assign(assigns, grid_item_class: grid_item_class, refresh_cooldown: @refresh_cooldown)

    ~H"""
    <div class="p-4">
      <div class="border-b border-base-content/30 pb-2 mb-4">
        <div class="flex items-center gap-2">
          <h1 class="text-lg">Your spaces</h1>

          <Layouts.action_button
            :if={@can_refresh_access?}
            class="phx-click-loading:[&>span]:animate-spin clickable"
            data-testid="refresh-access"
            disabled={@refresh_on_cooldown?}
            icon="hero-arrow-path-micro"
            phx-click="refresh_access"
            title="Refresh access"
          />

          <.link class="clickable ml-auto self-end" navigate={Path.account()} data-testid="account">Account</.link>
        </div>

        <div id="refresh-on-cooldown-message" role="status" phx-hook="AutoAnimate" class="opacity-70">
          <p :if={@refresh_on_cooldown?} class="text-sm flex items-center gap-2">
            <span
              aria-hidden="true"
              class="refresh-pie size-3 shrink-0 rounded-full"
              style={"--refresh-cooldown: #{@refresh_cooldown}ms"}
            />
            <span>Checking for new spaces...</span>
          </p>
        </div>
      </div>

      <div class="autogrid gap-4 [--autogrid-min:8rem]">
        <.link
          :for={entry <- @spaces}
          navigate={Path.to(entry.space)}
          data-testid="space"
          class={[
            @grid_item_class,
            "font-semibold",
            "leading-tight"
          ]}
        >
          <span>{entry.space.name}</span>
          <span
            :if={entry.onboarding?}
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
