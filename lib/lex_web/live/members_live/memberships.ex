defmodule LexWeb.MembersLive.Memberships do
  use LexWeb, :live_view
  use LiveDelegate, path: [:memberships]

  require Logger

  alias Lex.Accounts.Membership
  alias Lex.Accounts.Membership.Access
  alias Lex.Accounts.Privilege
  alias LexWeb.Components.Avatar
  alias LexWeb.Router.Path

  def on_mount(_params, _session, socket) do
    socket |> reload()
  end

  def reload(socket) do
    scope = socket.assigns.scope

    entries =
      scope
      |> Membership.list!()
      |> Enum.sort_by(&sort_key/1)

    socket |> delegate_assign(entries)
  end

  @impl true
  def handle_event(
        "toggle_privilege",
        %{"membership_id" => membership_id, "privilege" => value},
        socket
      ) do
    scope = socket.assigns.scope

    result =
      with {:ok, privilege} <- value |> Privilege.match(),
           {:ok, membership} <- scope |> Membership.get(membership_id) do
        privileges = membership.privileges |> toggle_privilege(privilege)
        scope |> Membership.set_privileges(membership, privileges)
      end

    socket = socket |> apply_membership_update(result, "Could not change privileges")
    {:noreply, socket}
  end

  def handle_event("disable", %{"membership_id" => membership_id}, socket) do
    scope = socket.assigns.scope

    result =
      with {:ok, membership} <- scope |> Membership.get(membership_id) do
        scope |> Membership.disable(membership)
      end

    socket = socket |> apply_membership_update(result, "Could not disable member")
    {:noreply, socket}
  end

  def handle_event("reinvite", %{"membership_id" => membership_id}, socket) do
    scope = socket.assigns.scope

    result =
      with {:ok, membership} <- scope |> Membership.get(membership_id) do
        scope |> Membership.reinvite(membership)
      end

    socket = socket |> apply_membership_update(result, "Could not reinvite member")
    {:noreply, socket}
  end

  attr :memberships, :list, required: true
  attr :scope, :map, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <div
      class={[
        "space-y-4",
        "relative"
      ]}
      data-testid="memberships"
      id="memberships-list"
      phx-hook="AutoAnimate"
    >
      <div :for={membership <- @memberships} id={"memberships-list-#{membership.id}"}>
        <.membership membership={membership} scope={@scope} />
      </div>
    </div>
    """
  end

  attr :membership, Membership, required: true
  attr :scope, :map, required: true

  defp membership(assigns) do
    owner? = assigns.membership.user_id == assigns.scope.space.owner_id
    self? = assigns.membership.user_id == assigns.scope.user.id
    protected? = owner? or self?

    show_actions? =
      not protected? and assigns.membership.status != :invited and
        can?(assigns.scope, :manage_members)

    assigns =
      assigns
      |> assign(:owner?, owner?)
      |> assign(:show_actions?, show_actions?)
      |> assign(:show_privileges?, not protected? and can?(assigns.scope, :manage_privileges))

    ~H"""
    <article
      class={[
        "rounded border border-base-content/10 bg-card px-4 py-4",
        @membership.status != :active && "opacity-80"
      ]}
      data-testid="membership"
    >
      <div class="flex flex-wrap items-center gap-2">
        <h2 class="font-semibold">
          <.member_identity membership={@membership} scope={@scope} />
        </h2>

        <div class="ml-auto">
          <.status_badges status={@membership.status} owner?={@owner?} />
        </div>
      </div>

      <div :if={@show_actions?}>
        <.membership_actions membership={@membership} />
      </div>

      <div
        :if={@show_privileges?}
        class={[
          "flex flex-wrap gap-2",
          "mt-4 border-t border-base-content/10 pt-3"
        ]}
      >
        <.privilege_controls membership={@membership} />
      </div>
    </article>
    """
  end

  attr :membership, Membership, required: true
  attr :scope, :map, required: true

  defp member_identity(assigns) do
    ~H"""
    <.link
      :if={@membership.status == :active}
      navigate={Path.to(@scope, @membership)}
      class="clickable"
    >
      <.member_label membership={@membership} />
    </.link>

    <span :if={@membership.status != :active} class="opacity-50">
      <.member_label membership={@membership} />
    </span>
    """
  end

  attr :membership, Membership, required: true

  defp member_label(assigns) do
    ~H"""
    <Avatar.render for={@membership} size="lg" />
    {@membership |> Membership.label()}
    """
  end

  attr :status, :atom, required: true
  attr :owner?, :boolean, required: true

  defp status_badges(assigns) do
    ~H"""
    <span :if={@status == :active && !@owner?} class="badge badge-sm badge-success">Active</span>
    <span :if={@status == :declined} class="badge badge-sm">Declined</span>
    <span :if={@status == :disabled} class="badge badge-sm badge-error">Disabled</span>
    <span :if={@status == :invited} class="badge badge-sm badge-warning">Pending</span>
    <span :if={@owner?} class="badge badge-sm badge-info">Owner</span>
    """
  end

  attr :membership, Membership, required: true

  defp membership_actions(assigns) do
    ~H"""
    <button
      :if={@membership.status == :active}
      class="btn btn-sm btn-ghost hover:btn-error"
      data-testid="disable-member"
      phx-click={delegate_event("disable")}
      phx-value-membership_id={@membership.id}
      type="button"
    >
      Disable
    </button>
    <button
      :if={@membership.status in [:declined, :disabled]}
      class="btn btn-sm btn-ghost hover:btn-info"
      data-testid="reinvite-member"
      phx-click={delegate_event("reinvite")}
      phx-value-membership_id={@membership.id}
      type="button"
    >
      Reinvite
    </button>
    """
  end

  attr :membership, Membership, required: true

  defp privilege_controls(assigns) do
    ~H"""
    <%= for privilege <- Access.available_privileges() do %>
      <% selected? = privilege in @membership.privileges %>
      <button
        aria-pressed={selected?}
        class={[
          "btn btn-sm",
          if(selected?, do: "btn-info", else: "btn-soft opacity-60 hover:btn-info transition")
        ]}
        data-testid="membership-privilege"
        phx-click={delegate_event("toggle_privilege")}
        phx-value-membership_id={@membership.id}
        phx-value-privilege={privilege}
        title={Privilege.description(privilege)}
        type="button"
      >
        {Privilege.label(privilege)}
      </button>
    <% end %>
    """
  end

  defp toggle_privilege(privileges, privilege) do
    if privilege in privileges do
      List.delete(privileges, privilege)
    else
      [privilege | privileges]
    end
  end

  defp apply_membership_update(socket, {:ok, _membership}, _message), do: socket |> reload()

  defp apply_membership_update(socket, error, message) do
    Logger.warning("#{message}: #{inspect(error)}")

    socket |> put_flash(:error, message)
  end

  defp sort_key(%Membership{status: :active} = member), do: {0, name_sort_key(member)}

  defp sort_key(%Membership{status: :invited, inserted_at: at}),
    do: {1, DateTime.to_unix(at, :microsecond)}

  defp sort_key(%Membership{status: :declined} = member), do: {2, name_sort_key(member)}
  defp sort_key(%Membership{status: :disabled} = member), do: {3, name_sort_key(member)}

  defp name_sort_key(%Membership{display_name: name, inserted_at: at}) do
    {is_nil(name), name, DateTime.to_unix(at, :microsecond)}
  end
end
