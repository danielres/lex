defmodule LexWeb.MemberLive.Taggings do
  use LexWeb, :live_view
  use LiveDelegate, path: [:taggings]

  alias Lex.Scope
  alias Lex.Topics.Tagging
  alias LexWeb.Layouts
  alias LexWeb.Live.Tagging.MemberForm
  alias LexWeb.Live.Tagging.ProfileTaggings
  alias LexWeb.MemberLive.Taggings.Form
  alias LexWeb.MemberLive.Taggings.Sorting

  delegate(:form, Form)
  delegate(:sorting, Sorting)

  def on_mount(params, session, socket) do
    profile = socket.assigns.host
    own_profile? = profile.id == socket.assigns.scope.membership.id

    socket
    |> subscribe(profile)
    |> delegate_assign(%{
      own_profile?: own_profile?
    })
    |> delegate_mount(params, session)
    |> reload()
  end

  defp subscribe(socket, profile) do
    if connected?(socket) do
      Phoenix.PubSub.subscribe(Lex.PubSub, Tagging.pub_sub_topic(profile))
    end

    socket
  end

  defp reload(socket) do
    profile = socket.assigns.host
    scope = socket.assigns.scope
    sorting = socket.assigns.taggings.sorting
    {:ok, taggings} = scope |> Tagging.profile(profile, sorting)

    socket |> delegate_assign(:list, taggings)
  end

  @impl true
  def handle_info(%{action: %{name: action}}, socket)
      when action in [:create, :destroy, :update] do
    {:noreply, reload(socket)}
  end

  @impl true
  def handle_event("mode:reset", _params, socket) do
    socket = socket |> assign(live_action: :show)

    {:noreply, socket}
  end

  def handle_event("remove", %{"id" => tagging_id}, socket) do
    scope = socket.assigns.scope

    result =
      with {:ok, tagging} <- Ash.get(Tagging, tagging_id, scope: scope) do
        Tagging.remove(tagging, scope: scope)
      end

    case result do
      {:ok, _tagging} ->
        socket =
          socket
          |> reload()
          |> Toast.put_toast(:info, "Endorsement removed")

        {:noreply, socket}

      {:error, _error} ->
        socket = socket |> Toast.put_toast(:error, "Could not remove endorsement")
        {:noreply, socket}
    end
  end

  attr(:taggings, :map, required: true)

  def render_sorting(assigns) do
    ~H"""
    <Sorting.render sorting={@taggings.sorting} />
    """
  end

  attr(:mode, :atom, required: true)
  attr(:taggings, :map, required: true)

  def render_form(assigns) do
    ~H"""
    <MemberForm.render event_prefix={delegate_event("form:")} form={@taggings.form} mode={@mode} />
    """
  end

  attr(:taggings, :map, required: true)
  attr(:own_profile?, :boolean, required: true)
  attr(:scope, Scope, required: true)

  def render_list(assigns) do
    ~H"""
    <ProfileTaggings.render taggings={@taggings} scope={@scope}>
      <:assessment_actions :let={group}>
        <.button_edit
          :if={group.self_assessment && Ash.can?({group.self_assessment, :update}, @scope)}
          phx-click={delegate_event("form:edit")}
          phx-value-id={group.self_assessment.id}
          aria-label={"Edit #{group.topic.name} assessment"}
        />

        <.button_edit
          :if={@own_profile? && is_nil(group.self_assessment)}
          phx-click={delegate_event("form:new")}
          phx-value-topic-id={group.topic.id}
          aria-label={"Add #{group.topic.name} assessment"}
        />
      </:assessment_actions>

      <:endorsement_actions :let={entry}>
        <.button_edit
          :if={Ash.can?({entry.endorsement, :update}, @scope)}
          phx-click={delegate_event("form:edit")}
          phx-value-id={entry.endorsement.id}
          aria-label={"Edit #{entry.topic.name} endorsement"}
        />

        <button
          :if={
            Ash.can?({entry.endorsement, :destroy}, @scope) &&
              !Ash.can?({entry.endorsement, :update}, @scope)
          }
          type="button"
          class={[
            "btn btn-circle btn-ghost btn-xs hover:btn-error",
            "opacity-50 hover:opacity-100 transition",
            "ml-auto"
          ]}
          phx-click={delegate_event("remove")}
          phx-value-id={entry.endorsement.id}
          data-confirm={~s(Remove this endorsement from your profile?)}
          aria-label={"Remove #{entry.topic.name} endorsement"}
        >
          <.icon name="hero-x-mark" class="size-4" />
        </button>
      </:endorsement_actions>
    </ProfileTaggings.render>
    """
  end

  attr(:rest, :global)

  defp button_edit(assigns) do
    ~H"""
    <button
      type="button"
      class="btn btn-circle btn-ghost btn-xs hover:btn-info ml-auto"
      {@rest}
    >
      <.icon name="hero-pencil-micro" />
    </button>
    """
  end

  attr(:mode, :atom, required: true)

  def button_sort(assigns) do
    ~H"""
    <Layouts.action_button
      active?={@mode == :sort_taggings}
      icon="hero-arrows-up-down"
      phx-click={delegate_event((@mode == :sort_taggings && "mode:reset") || "sorting:start")}
      title="Sort"
    />
    """
  end

  attr(:mode, :atom, required: true)

  def button_add(assigns) do
    ~H"""
    <Layouts.action_button
      active?={@mode == :add_tagging}
      icon="hero-plus-micro"
      phx-click={delegate_event((@mode == :add_tagging && "mode:reset") || "form:new")}
      title="Add assessment"
    />
    """
  end
end
