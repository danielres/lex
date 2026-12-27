defmodule LexWeb.AdminLive.Invites do
  use LexWeb, :live_view
  use LiveDelegate, path: [:invites]

  alias Lex.Access.Invitations
  alias LexWeb.Layouts

  def on_mount(_, _, socket), do: socket |> delegate_assign(%{open?: false}) |> reload()

  def reload(socket) do
    socket
    |> delegate_assign(:entries, Invitations.list(socket.assigns.scope))
    |> delegate_assign(:form, to_form(%{}, as: :invitation))
  end

  @impl true
  def handle_event("toggle", _, socket),
    do: {:noreply, delegate_assign(socket, :open?, !socket.assigns.invites.open?)}

  def handle_event("invite", %{"invitation" => %{"email" => email}}, socket),
    do: finish(socket, Invitations.invite(socket.assigns.scope, email))

  def handle_event("revoke", %{"id" => id}, socket),
    do: finish(socket, Invitations.revoke(socket.assigns.scope, id))

  defp finish(socket, :ok), do: {:noreply, reload(socket)}

  defp finish(socket, _),
    do: {:noreply, Toast.put_toast(socket, :error, "Could not update invitation")}

  attr :invites, :map, required: true
  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-4">
      <.form for={@invites.form} id="invite-email" phx-submit={delegate_event("invite")}>
        <.input field={@invites.form[:email]} type="email" label="Google account email" required />
        <p class="mb-3 text-sm opacity-70">
          Share the sign-in address yourself. No email will be sent.
        </p>
        <button id="submit-invite" class="btn btn-primary" type="submit">Invite</button>
      </.form>
      <div
        :for={invite <- @invites.entries}
        id={"invite-#{invite.id}"}
        class="flex items-center justify-between gap-3"
      >
        <span class="truncate">{invite.email}</span>
        <button
          type="button"
          class="btn btn-sm"
          phx-click={delegate_event("revoke")}
          phx-value-id={invite.id}
        >Revoke</button>
      </div>
    </div>
    """
  end

  attr :invites, :map, required: true
  attr :scope, :map, required: true

  def button_toggle(assigns) do
    ~H"""
    <Layouts.action_button
      :if={can?(@scope, :manage_members)}
      active?={@invites.open?}
      data-testid="add-members-button"
      icon="hero-user-plus-micro"
      phx-click={delegate_event("toggle")}
      title="Add members"
    />
    """
  end
end
