defmodule LexWeb.PageLive.Member do
  use LexWeb, :live_view
  use LiveDelegate

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Wiki.Page
  alias LexWeb.Components.Avatar
  alias LexWeb.PageLive.Member.Taggings
  alias LexWeb.Router.Path
  alias Utils.Time

  delegate(:taggings, Taggings, mount: false, info: false)

  def after_load(socket) do
    socket
    |> subscribe_to_profile()
    |> Taggings.after_load()
  end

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

  def handle_info(%Notification{} = notification, socket),
    do: Taggings.handle_info(notification, socket)

  def resource, do: Membership

  def load(scope, slug, local_settings) do
    with {:ok, %Membership{} = member} <-
           Membership.get_active_by_slug(slug, scope: scope, not_found_error?: false),
         {:ok, page} <- scope |> Page.description(member),
         {:ok, taggings} <- scope |> Taggings.load(member, local_settings) do
      {:ok,
       %{
         page: page,
         title: member.display_name,
         active_section: "members",
         variant_data: %{resource: member, taggings: taggings}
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

  attr(:resource, Membership, required: true)

  def info(assigns) do
    ~H"""
    <div data-testid="member-info">Member for: {Time.relative(@resource.inserted_at)}</div>
    """
  end

  attr(:live_action, :atom, required: true)
  attr(:scope, Lex.Scope, required: true)
  attr(:variant_data, :map, required: true)
  slot(:editor, required: true)

  def body(assigns) do
    editor_only? = assigns.live_action in [:editing, :revisions]
    assigns = assign(assigns, :editor_only?, editor_only?)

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

        <div :if={!@editor_only?} class="-mt-9">
          <Taggings.render
            member={@variant_data.resource}
            scope={@scope}
            taggings={@variant_data.taggings}
          />
        </div>
      </div>
    </div>
    """
  end

  defp subscribe_to_profile(socket) do
    scope = socket.assigns.scope
    member = socket.assigns.variant_data.resource
    previous = socket.assigns[:profile_subscription]

    if connected?(socket) && member.user_id != previous do
      if previous,
        do: Phoenix.PubSub.unsubscribe(Lex.PubSub, "membership:#{scope.space.id}:#{previous}")

      if member.user_id != scope.user.id do
        :ok = Membership.subscribe(scope, member.user_id)
        assign(socket, :profile_subscription, member.user_id)
      else
        assign(socket, :profile_subscription, nil)
      end
    else
      socket
    end
  end
end
