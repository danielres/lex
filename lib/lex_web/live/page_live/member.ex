defmodule LexWeb.PageLive.Member do
  use LexWeb, :live_view
  use LiveDelegate, path: [:variant]

  alias __MODULE__, as: This
  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Wiki.Page
  alias LexWeb.Components.Avatar
  alias LexWeb.Router.Path
  alias Utils.Time

  delegate(:taggings, This.Taggings, mount: false, info: :all)

  def resource, do: Membership

  def after_load(socket), do: This.Taggings.after_load(socket)

  @impl true
  def handle_event("membership_info:open", _params, %{assigns: %{live_action: :show}} = socket) do
    {:noreply, assign(socket, :live_action, :membership_info)}
  end

  def handle_event(
        "membership_info:done",
        _params,
        %{assigns: %{live_action: :membership_info}} = socket
      ) do
    {:noreply, assign(socket, :live_action, :show)}
  end

  def handle_event("membership_info:" <> _event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(
        %Notification{resource: Membership, data: %Membership{id: id, status: status}},
        %{assigns: %{variant_data: %{resource: %Membership{id: id}}, scope: scope}} = socket
      )
      when status != :active do
    socket =
      socket
      |> Toast.put_toast(:error, "This profile is no longer accessible")
      |> push_navigate(to: Path.members(scope))

    {:noreply, socket}
  end

  def load(scope, slug, _local_settings) do
    with {:ok, %Membership{} = member} <-
           Membership.get_active_by_slug(slug, scope: scope, not_found_error?: false),
         {:ok, page} <- scope |> Page.description(member) do
      {:ok,
       %{
         page: page,
         title: member.display_name,
         active_section: "members",
         variant_data: %{resource: member}
       }}
    else
      {:ok, nil} -> {:redirect, Path.to(scope.space), "Member not found"}
      {:error, _error} = error -> error
    end
  end

  attr(:scope, Lex.Scope, required: true)

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.members(@scope)} class="clickable">Members</.link>
    """
  end

  attr :rest, :global, include: ~w(popovertarget popovertargetaction)

  def render_button(assigns) do
    ~H"""
    <button
      type="button"
      class="clickable flex gap-3 items-center"
      data-testid="membership-info-open"
      phx-click={delegate_event("membership_info:open")}
      {@rest}
    >
      <.icon name="hero-information-circle-mini" /> Membership info
    </button>
    """
  end

  attr :member, Membership, required: true
  attr :class, :string, default: ""

  def membership_info(assigns) do
    ~H"""
    <div id="membership-info" class={@class} data-testid="member-info">
      <h3 class="opacity-80 small-caps inline mr-1">Joined</h3>
      <span class="text-xs">{if @member.joined_at,
        do: Time.relative(@member.joined_at),
        else: "Unknown"}</span>
    </div>
    """
  end

  attr(:live_action, :atom, required: true)
  attr(:scope, Lex.Scope, required: true)
  attr(:variant_data, :map, required: true)
  slot(:editor, required: true)

  def body(assigns) do
    editor_only? = assigns.live_action in [:editing, :revisions]
    assigns = assigns |> assign(editor_only?: editor_only?)

    ~H"""
    <div id="member-profile" phx-hook="AutoAnimate" class="relative">
      <div :if={!@editor_only?} class="mt-4 mb-8" id="member-profile-avatar">
        <Avatar.render for={@variant_data.resource} size="2xl" />
      </div>

      <div
        id="member-profile-panels"
        phx-hook="AutoAnimate"
        class={[
          "relative",
          "grid gap-2",
          !@editor_only? && "md:grid-cols-[2fr_1fr]"
        ]}
      >
        <div
          :if={@editor != []}
          class={["description-editor"]}
        >
          {render_slot(@editor)}
        </div>

        <div :if={!@editor_only?} class="md:-mt-9">
          <This.Taggings.render
            member={@variant_data.resource}
            scope={@scope}
            taggings={@variant_data.taggings}
          />
        </div>
      </div>
    </div>
    """
  end
end
