defmodule LexWeb.AdminLive.Memberships do
  use LexWeb, :live_view
  use LiveDelegate, path: [:memberships]

  require Logger

  alias Lex.Accounts.Membership
  alias Lex.Accounts.Membership.Permissions
  alias Lex.Accounts.Privilege
  alias LexWeb.Components.Avatar
  alias LexWeb.Components.Dropdown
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

    socket = socket |> apply_membership_update(result, "Could not reopen onboarding")
    {:noreply, socket}
  end

  attr :origins, :map, default: %{}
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
      <article
        :for={membership <- @memberships}
        id={"memberships-list-#{membership.id}"}
        class={[
          "rounded border border-base-content/10 bg-card px-4 py-4",
          membership.status != :active && "opacity-80"
        ]}
        data-testid="membership"
      >
        <.membership membership={membership} scope={@scope} />
        <p
          :for={origin <- Map.get(@origins, membership.user_id, [])}
          class="mt-1 text-sm text-base-content/65"
        >
          {origin_label(origin)}
        </p>
      </article>
    </div>
    """
  end

  attr :membership, Membership, required: true
  attr :scope, :map, required: true

  defp membership(assigns) do
    %{membership: membership, scope: scope} = assigns
    owner? = membership.user_id == scope.space.owner_id
    self? = membership.user_id == scope.user.id
    protected? = owner? or self?

    show_actions? =
      not protected? and membership.status in [:active, :disabled, :declined] and
        can?(scope, :manage_members)

    privileges =
      if self?, do: Permissions.effective_privileges(scope), else: membership.privileges

    assigns =
      assigns
      |> assign(:owner?, owner?)
      |> assign(:show_actions?, show_actions?)
      |> assign(:privileges, privileges)
      |> assign(
        :privileges_editable?,
        membership.status == :active and not protected? and can?(scope, :manage_privileges)
      )

    ~H"""
    <div class={[
      @membership.status == :disabled && "saturate-0"
    ]}>
      <div class={[
        "flex flex-wrap items-center gap-2"
      ]}>
        <%= if @membership.status == :active do %>
          <.link class="clickable" navigate={Path.to(@scope, @membership)}>
            <.member_label membership={@membership} />
          </.link>
        <% else %>
          <span class="opacity-50">
            <.member_label membership={@membership} />
          </span>
        <% end %>

        <div class="ml-auto">
          <.status_badge
            membership={@membership}
            owner?={@owner?}
            show_actions?={@show_actions?}
          />
        </div>
      </div>

      <div class={[
        "flex flex-wrap gap-2",
        "mt-4"
      ]}>
        <.privilege_controls
          editable?={@privileges_editable?}
          membership_id={@membership.id}
          privileges={@privileges}
        />
      </div>
    </div>
    """
  end

  attr :membership, Membership, required: true

  defp member_label(assigns) do
    ~H"""
    <Avatar.render for={@membership} size="lg" />
    {@membership |> Membership.label()}
    """
  end

  attr :membership, Membership, required: true
  attr :owner?, :boolean, required: true
  attr :show_actions?, :boolean, required: true

  defp status_badge(assigns) do
    status = assigns.membership.status
    {label, color_class} = status |> status_label(assigns.owner?)

    assigns =
      assigns
      |> assign(:label, label)
      |> assign(:badge_class, "btn btn-sm rounded-full #{color_class}")

    ~H"""
    <%= if @show_actions? do %>
      <Dropdown.render
        id={"membership-actions-#{@membership.id}-#{@membership.status}"}
        class={@badge_class}
        content_class="dropdown-end"
        open?={false}
      >
        {@label}

        <:content>
          <div class={[
            "bg-base-300",
            "w-24",
            "mt-2 px-0 py-0",
            "rounded-box",
            "grid gap-2"
          ]}>
            <%!-- <Dropdown.wrapper> --%>
            <.membership_actions membership={@membership} />
            <%!-- </Dropdown.wrapper> --%>
          </div>
        </:content>
      </Dropdown.render>
    <% else %>
      <span class={@badge_class}>{@label}</span>
    <% end %>
    """
  end

  defp origin_label({:telegram, title}), do: "Telegram · #{title}"
  defp origin_label({:direct, name}), do: "Access granted by #{name || "former member"}"

  defp status_label(_status, true), do: {"Owner", "btn-info pointer-events-none"}
  defp status_label(:active, false), do: {"Active", "btn-success"}
  defp status_label(:inactive, false), do: {"Inactive", ""}
  defp status_label(:unverified, false), do: {"Verification pending", ""}
  defp status_label(:declined, false), do: {"Declined", ""}
  defp status_label(:disabled, false), do: {"Disabled", ""}
  defp status_label(:invited, false), do: {"Pending", "btn-warning"}

  attr :membership, Membership, required: true

  defp membership_actions(assigns) do
    ~H"""
    <button
      :if={@membership.status == :active}
      class="btn btn-sm btn-error rounded-full"
      data-testid="disable-member"
      phx-click={delegate_event("disable")}
      phx-value-membership_id={@membership.id}
      type="button"
    >
      Disable
    </button>
    <button
      :if={@membership.status in [:declined, :disabled]}
      class="btn btn-sm btn-success rounded-full"
      data-testid="reinvite-member"
      phx-click={delegate_event("reinvite")}
      phx-value-membership_id={@membership.id}
      type="button"
    >
      Reopen onboarding
    </button>
    """
  end

  attr :editable?, :boolean, required: true
  attr :membership_id, :string, required: true
  attr :privileges, :list, required: true

  defp privilege_controls(assigns) do
    ~H"""
    <%= for privilege <- Privilege.values() do %>
      <% selected? = privilege in @privileges %>
      <button
        aria-pressed={selected?}
        class={[
          "btn btn-sm",
          if(selected?, do: "btn-info", else: "btn-soft opacity-60 hover:btn-info transition")
        ]}
        data-testid="membership-privilege"
        inert={!@editable?}
        phx-click={delegate_event("toggle_privilege")}
        phx-value-membership_id={@membership_id}
        phx-value-privilege={privilege}
        type="button"
      >
        {Privilege.description(privilege)}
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

    socket |> Toast.put_toast(:error, message)
  end

  defp sort_key(%Membership{status: :active} = member), do: {0, name_sort_key(member)}

  defp sort_key(%Membership{status: :invited, inserted_at: at}),
    do: {1, DateTime.to_unix(at, :microsecond)}

  defp sort_key(%Membership{status: :declined} = member), do: {2, name_sort_key(member)}

  defp sort_key(%Membership{status: status} = member) when status in [:inactive, :unverified],
    do: {4, name_sort_key(member)}

  defp sort_key(%Membership{status: :disabled} = member), do: {3, name_sort_key(member)}

  defp name_sort_key(%Membership{display_name: name, inserted_at: at}) do
    {is_nil(name), name, DateTime.to_unix(at, :microsecond)}
  end
end
