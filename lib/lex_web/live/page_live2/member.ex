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
  alias LexWeb.MemberLive.Taggings.Form
  alias LexWeb.PageLive2.Member.Taggings
  alias LexWeb.Router.Path
  alias Utils.Time

  delegate(:tagging, Taggings, mount: false, info: false)

  def after_load(socket), do: Taggings.after_load(socket)

  @impl true
  def handle_info(%Notification{resource: Topics.Tagging} = notification, socket),
    do: Taggings.handle_info(notification, socket)

  def handle_info(%Notification{}, socket), do: {:noreply, socket}

  def resource, do: Membership

  def can_edit?(scope, %{resource: member}), do: scope |> Membership.can_edit_page?(member)

  def load(scope, slug) do
    with {:ok, %Membership{} = member} <-
           Membership.get_active_by_slug(slug, scope: scope, not_found_error?: false),
         {:ok, page} <- scope |> Page.description(member),
         {:ok, tagging} <- scope |> Taggings.load(member) do
      {:ok,
       %{
         page: page,
         title: member.display_name,
         active_section: "members",
         variant_data: %{resource: member, tagging: tagging}
       }}
    end
  end

  attr(:scope, Lex.Scope, required: true)

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.members(@scope)} class="clickable">Members</.link>
    """
  end

  attr(:variant_data, :map, required: true)

  def info(assigns) do
    ~H"""
    <div>Member for: {Time.relative(@variant_data.resource.inserted_at)}</div>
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
    show_taggings? = assigns.live_action not in [:editing, :revisions]
    show_tagging_actions? = assigns.live_action == :show
    show_card_actions? = show_tagging_actions? and is_nil(form)
    tagging_mode = if form[:tagging_id], do: :edit_tagging, else: :add_tagging

    assigns =
      assigns
      |> assign(:form, form)
      |> assign(:own_profile?, own_profile?)
      |> assign(:show_card_actions?, show_card_actions?)
      |> assign(:show_taggings?, show_taggings?)
      |> assign(:show_tagging_actions?, show_tagging_actions?)
      |> assign(:tagging_mode, tagging_mode)
      |> assign(:taggings, tagging.list)

    ~H"""
    <div class="space-y-4">
      <Avatar.render for={@variant_data.resource} size="2xl" />

      <section
        :if={@show_taggings? and (@show_tagging_actions? or @taggings.groups != [])}
        class="space-y-2"
      >
        <div :if={@show_tagging_actions?} class="flex justify-end">
          <Layouts.action_button
            :if={is_nil(@form)}
            data-testid={if @own_profile?, do: "assessment-start", else: "endorsement-start"}
            icon="hero-plus-micro"
            phx-click="variant:tagging:start"
            title={if @own_profile?, do: "Add assessment", else: "Endorse"}
          />
          <button
            :if={@form}
            class="btn btn-ghost"
            data-testid="assessment-cancel"
            phx-click="variant:tagging:cancel"
            type="button"
          >
            Cancel
          </button>
        </div>
        <Form.render
          :if={@show_tagging_actions? and @form}
          event_prefix="variant:tagging:"
          form={@form}
          mode={@tagging_mode}
        />
        <Tagging.Components.sort_controls
          :if={@taggings.groups != []}
          alpha_label="Topic name"
          event="variant:tagging:sort"
          sorting={@variant_data.tagging.sorting}
        />
        <Tagging.ProfileTaggings.render
          :if={@taggings.groups != []}
          scope={@scope}
          taggings={@taggings}
        >
          <:assessment_actions :let={group} :if={@show_card_actions? and @own_profile?}>
            <Layouts.action_button
              :if={group.self_assessment}
              data-testid="assessment-edit"
              icon="hero-pencil-micro"
              phx-click="variant:tagging:start_edit"
              phx-value-id={group.self_assessment.id}
              title={"Edit #{group.topic.name} assessment"}
            />
          </:assessment_actions>
          <:endorsement_actions :let={entry} :if={@show_card_actions?}>
            <Layouts.action_button
              :if={entry.endorsement.tagged_by_membership_id == @scope.membership.id}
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

      <div
        :if={@editor != []}
        class={[
          "description-editor",
          @show_taggings? && "max-h-64 overflow-y-auto"
        ]}
      >
        {render_slot(@editor)}
      </div>
    </div>
    """
  end
end
