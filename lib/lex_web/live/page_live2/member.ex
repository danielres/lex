defmodule LexWeb.PageLive2.Member do
  use LexWeb, :live_view
  use LiveDelegate

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Topics
  alias Lex.Wiki.Page
  alias LexWeb.Components.Avatar
  alias LexWeb.Layouts
  alias LexWeb.Live.Tagging
  alias LexWeb.PageLive2.Member.Taggings
  alias LexWeb.Router.Path
  alias Utils.Time

  delegate(:tagging, Taggings, mount: false, info: false)

  def after_load(socket) do
    socket
    |> subscribe_to_profile()
    |> Taggings.after_load()
  end

  @impl true
  def handle_info(%Notification{resource: Topics.Tagging} = notification, socket),
    do: Taggings.handle_info(notification, socket)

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

  def handle_info(%Notification{}, socket), do: {:noreply, socket}

  def resource, do: Membership

  def load(scope, slug, local_settings) do
    sorting = Tagging.Sorting.load(scope, local_settings, :member_taggings)

    with {:ok, %Membership{} = member} <-
           Membership.get_active_by_slug(slug, scope: scope, not_found_error?: false),
         {:ok, page} <- scope |> Page.description(member),
         {:ok, tagging} <- scope |> Taggings.load(member, sorting) do
      {:ok,
       %{
         page: page,
         title: member.display_name,
         active_section: "members",
         variant_data: %{resource: member, tagging: tagging}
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
    data = assigns.variant_data
    member = data.resource
    tagging = data.tagging
    form = tagging.form

    own_profile? = Taggings.own_profile?(assigns.scope, member)
    editor_only? = assigns.live_action in [:editing, :revisions]

    assigns =
      assigns
      |> assign(:editor_only?, editor_only?)
      |> assign(:form, form)
      |> assign(:own_profile?, own_profile?)
      |> assign(:taggings, tagging.list)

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
          <.taggings {assigns} />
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

  defp taggings(assigns) do
    ~H"""
    <section class="space-y-2">
      <div class="flex justify-end gap-1">
        <Tagging.Components.sort_controls_dropdown
          sorting={@variant_data.tagging.sorting}
          taggings={@taggings.groups}
        />

        <Layouts.action_button
          :if={is_nil(@form)}
          data-testid={if @own_profile?, do: "assessment-start", else: "endorsement-start"}
          icon="hero-plus-micro"
          phx-click="variant:tagging:start"
          title={if @own_profile?, do: "Add assessment", else: "Endorse"}
        />

        <Layouts.action_button
          :if={@form}
          data-testid="assessment-cancel"
          icon="hero-x-mark-micro"
          phx-click="variant:tagging:cancel"
          title="Cancel"
        />
      </div>

      <div id="taggings-form" phx-hook="AutoAnimate">
        <Tagging.MemberForm.render
          :if={@form}
          event_prefix="variant:tagging:"
          form={@form}
          mode={if @form[:tagging_id], do: :edit_tagging, else: :add_tagging}
          class="bg-base-300 p-4"
        />
      </div>

      <Tagging.ProfileTaggings.render
        :if={@taggings.groups != []}
        scope={@scope}
        taggings={@taggings}
      >
        <:assessment_actions :let={group} :if={is_nil(@form) and @own_profile?}>
          <Layouts.action_button
            :if={group.self_assessment}
            class="btn-xs"
            data-testid="assessment-edit"
            icon="hero-pencil-micro"
            phx-click="variant:tagging:start_edit"
            phx-value-id={group.self_assessment.id}
            title={"Edit #{group.topic.name} assessment"}
          />
        </:assessment_actions>

        <:endorsement_actions :let={entry} :if={is_nil(@form)}>
          <Layouts.action_button
            :if={entry.endorsement.tagged_by_membership_id == @scope.membership.id}
            class="btn-xs"
            data-testid="endorsement-edit"
            icon="hero-pencil-micro"
            phx-click="variant:tagging:start_edit"
            phx-value-id={entry.endorsement.id}
            title={"Edit #{entry.topic.name} endorsement"}
          />
          <button
            :if={@own_profile?}
            aria-label={"Remove #{entry.topic.name} endorsement"}
            class="btn btn-circle btn-ghost btn-xs hover:btn-error"
            data-confirm="Remove this endorsement from your profile?"
            data-testid="endorsement-remove"
            phx-click="variant:tagging:remove"
            phx-value-id={entry.endorsement.id}
            type="button"
          >
            <.icon name="hero-x-mark" class="size-4" />
          </button>
        </:endorsement_actions>
      </Tagging.ProfileTaggings.render>
    </section>
    """
  end
end
