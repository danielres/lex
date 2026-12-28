defmodule LexWeb.AdminLive.WhitelistedEmails do
  use LexWeb, :live_view
  use LiveDelegate, path: [:whitelisted_emails]

  alias Lex.Access.WhitelistedEmails
  alias LexWeb.Layouts

  def on_mount(_, _, socket), do: socket |> delegate_assign(%{open?: false}) |> reload()

  def reload(socket) do
    socket
    |> delegate_assign(:entries, WhitelistedEmails.list(socket.assigns.scope))
    |> delegate_assign(:form, to_form(%{}, as: :whitelisted_email))
  end

  @impl true
  def handle_event("toggle", _, socket),
    do: {:noreply, delegate_assign(socket, :open?, !socket.assigns.whitelisted_emails.open?)}

  def handle_event("add", %{"whitelisted_email" => %{"email" => email}}, socket),
    do: finish(socket, WhitelistedEmails.add(socket.assigns.scope, email))

  def handle_event("remove", %{"id" => id}, socket),
    do: finish(socket, WhitelistedEmails.remove(socket.assigns.scope, id))

  defp finish(socket, :ok), do: {:noreply, reload(socket)}

  defp finish(socket, _),
    do: {:noreply, Toast.put_toast(socket, :error, "Could not update the email whitelist.")}

  attr :whitelisted_emails, :map, required: true
  @impl true
  def render(assigns) do
    ~H"""
    <div class="space-y-4">
      <div>
        <h2 class="font-semibold">Whitelisted email addresses</h2>
        <p class="mt-1 text-sm opacity-70">
          People with these addresses can join this space by signing in with Google.
        </p>
      </div>
      <.form
        for={@whitelisted_emails.form}
        id="whitelist-email"
        phx-submit={delegate_event("add")}
        class="space-y-2"
      >
        <.input
          field={@whitelisted_emails.form[:email]}
          type="email"
          label="Google account email"
          required
        />
        <button id="add-whitelisted-email" class="btn btn-info" type="submit">Add</button>
      </.form>
      <div
        :for={entry <- @whitelisted_emails.entries}
        id={"whitelisted-email-#{entry.id}"}
        class="flex items-center justify-between gap-3"
      >
        <span class="min-w-0 break-all">{entry.email}</span>
        <button
          id={"remove-email-#{entry.id}"}
          type="button"
          class="btn btn-sm"
          aria-label={"Remove #{entry.email}"}
          phx-click={delegate_event("remove")}
          phx-value-id={entry.id}
        >Remove</button>
      </div>
    </div>
    """
  end

  attr :whitelisted_emails, :map, required: true
  attr :scope, :map, required: true

  def button_toggle(assigns) do
    ~H"""
    <Layouts.action_button
      :if={can?(@scope, :manage_members)}
      active?={@whitelisted_emails.open?}
      data-testid="manage-access-button"
      icon="hero-user-plus-micro"
      phx-click={delegate_event("toggle")}
      title="Manage access"
    />
    """
  end
end
