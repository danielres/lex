defmodule LexWeb.PageLive2.Member do
  use LexWeb, :html

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Topics
  alias Lex.Wiki.Page
  alias LexWeb.Components.Avatar
  alias LexWeb.Layouts
  alias LexWeb.Live.Tagging
  alias LexWeb.MemberLive.Taggings.Form
  alias LexWeb.Router.Path
  alias Utils.Time

  def resource, do: Membership

  def can_edit?(scope, %{resource: member}), do: scope |> Membership.can_edit_page?(member)

  def load(scope, slug) do
    sorting = %{by: :interest, direction: :desc}

    with {:ok, %Membership{} = member} <-
           Membership.get_active_by_slug(slug, scope: scope, not_found_error?: false),
         {:ok, page} <- scope |> Page.description(member),
         {:ok, taggings} <- scope |> Topics.Tagging.profile(member, sorting) do
      {:ok,
       %{
         page: page,
         title: member.display_name,
         active_section: "members",
         variant_data: %{
           tagging_form: nil,
           resource: member,
           sorting: sorting,
           taggings: taggings
         }
       }}
    end
  end

  def after_load(socket) do
    if Phoenix.LiveView.connected?(socket),
      do: socket |> replace_subscription(),
      else: socket
  end

  def handle_info(
        %Notification{resource: Topics.Tagging, data: %{taggable_id: taggable_id}},
        socket
      ) do
    data = socket.assigns.variant_data
    member = data.resource
    sorting = data.sorting

    socket =
      if taggable_id == member.id do
        socket |> reload_taggings(sorting)
      else
        socket
      end

    {:noreply, socket}
  end

  def handle_info(_notification, socket), do: {:noreply, socket}

  def handle_event("sort_topics", %{"by" => by}, socket) do
    sorting = socket.assigns.variant_data.sorting

    socket =
      case Tagging.Sorting.change(sorting, by) do
        {:ok, sorting} -> socket |> reload_taggings(sorting)
        :error -> socket
      end

    {:noreply, socket}
  end

  def handle_event("tagging:start", _params, socket) do
    scope = socket.assigns.scope
    data = socket.assigns.variant_data

    socket =
      case Ash.read(Topics.Topic, scope: scope) do
        {:ok, topics} ->
          tagged_topics = tagged_topic_ids(data.taggings, scope.membership.id)
          topics = Enum.reject(topics, &MapSet.member?(tagged_topics, &1.id))
          form = Form.build(topics, own_profile?(scope, data.resource))
          socket |> put_tagging_form(form)

        {:error, _error} ->
          Toast.put_toast(socket, :error, "Could not load topics")
      end

    {:noreply, socket}
  end

  def handle_event("tagging:start_edit", %{"id" => id}, socket) do
    scope = socket.assigns.scope
    data = socket.assigns.variant_data

    socket =
      with %Topics.Tagging{} = tagging <- find_tagging(data.taggings, id),
           true <- Ash.can?({tagging, :update}, scope) do
        form =
          [tagging.topic]
          |> Form.build(own_profile?(scope, data.resource))
          |> Form.with_params(tagging)
          |> Map.put(:tagging_id, tagging.id)

        socket |> put_tagging_form(form)
      else
        _ -> socket
      end

    {:noreply, socket}
  end

  def handle_event(
        "tagging:validate",
        %{"tagging" => params},
        %{assigns: %{variant_data: %{tagging_form: %{} = form}}} = socket
      ) do
    socket = socket |> put_tagging_form(Form.with_params(form, params))

    {:noreply, socket}
  end

  def handle_event("tagging:cancel", _params, socket) do
    socket = socket |> put_tagging_form(nil)

    {:noreply, socket}
  end

  def handle_event(
        "tagging:save",
        %{"tagging" => params},
        %{assigns: %{variant_data: %{tagging_form: %{} = form}}} = socket
      ) do
    scope = socket.assigns.scope
    data = socket.assigns.variant_data
    topic_id = params["topic_id"]
    topic = Enum.find(form.topics, &(&1.id == topic_id))
    label = if form.own_profile?, do: "Assessment", else: "Endorsement"
    dimensions = tagging_dimensions(params, form.own_profile?)
    text = params["text"] || ""
    has_rating? = Enum.any?(dimensions, fn {_key, rating} -> rating != 0 end)

    result =
      cond do
        is_nil(topic) ->
          {:error, :invalid}

        !has_rating? and String.trim(text) == "" ->
          {:error, :empty}

        true ->
          content = %{dimensions: dimensions, text: text}
          Topics.Tagging.set(data.resource, topic, scope.membership, content, scope: scope)
      end

    socket =
      case result do
        {:ok, %Topics.Tagging{}} ->
          socket
          |> put_tagging_form(nil)
          |> Toast.put_toast(:info, "#{label} saved")

        {:error, :empty} ->
          message =
            if form.own_profile?,
              do: "Add a rating or notes before saving",
              else: "Enter an endorsement before saving"

          Toast.put_toast(socket, :error, message)

        _error ->
          Toast.put_toast(socket, :error, "Could not save #{String.downcase(label)}")
      end

    {:noreply, socket}
  end

  def handle_event("tagging:remove", params, socket) do
    data = socket.assigns.variant_data
    id = params["id"] || data.tagging_form[:tagging_id]
    tagging = find_tagging(data.taggings, id)
    socket = if tagging, do: socket |> remove_tagging(tagging), else: socket

    {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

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
    form = data.tagging_form
    taggings = data.taggings
    own_profile? = own_profile?(assigns.scope, member)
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
      |> assign(:taggings, taggings)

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
          event="variant:sort_topics"
          sorting={@variant_data.sorting}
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

  defp replace_subscription(socket) do
    member = socket.assigns.variant_data.resource
    subscription = Topics.Tagging.pub_sub_topic(member)
    previous_subscription = socket.assigns[:member_taggings_subscription]

    if previous_subscription, do: Phoenix.PubSub.unsubscribe(Lex.PubSub, previous_subscription)
    Phoenix.PubSub.subscribe(Lex.PubSub, subscription)
    socket |> assign(:member_taggings_subscription, subscription)
  end

  defp own_profile?(scope, member), do: scope.membership.id == member.id

  defp tagged_topic_ids(taggings, author_id) do
    for group <- taggings.groups,
        tagging <- group_taggings(group),
        tagging.tagged_by_membership_id == author_id,
        into: MapSet.new(),
        do: tagging.topic_id
  end

  defp find_tagging(taggings, id) do
    Enum.find_value(taggings.groups, fn group ->
      Enum.find(group_taggings(group), &(&1.id == id))
    end)
  end

  defp group_taggings(group), do: List.wrap(group.self_assessment) ++ group.endorsements

  defp tagging_dimensions(_params, false), do: %{}

  defp tagging_dimensions(params, true) do
    %{
      "interest" => String.to_integer(params["interest"]),
      "experience" => String.to_integer(params["experience"])
    }
  end

  defp put_tagging_form(socket, form) do
    socket |> update(:variant_data, &%{&1 | tagging_form: form})
  end

  defp remove_tagging(socket, tagging) do
    scope = socket.assigns.scope
    label = if Topics.Tagging.self_assessment?(tagging), do: "Assessment", else: "Endorsement"

    case Topics.Tagging.remove(tagging, scope: scope) do
      {:ok, _tagging} ->
        socket
        |> put_tagging_form(nil)
        |> Toast.put_toast(:info, "#{label} removed")

      {:error, _error} ->
        Toast.put_toast(socket, :error, "Could not remove #{String.downcase(label)}")
    end
  end

  defp reload_taggings(socket, sorting) do
    scope = socket.assigns.scope
    data = socket.assigns.variant_data

    case scope |> Topics.Tagging.profile(data.resource, sorting) do
      {:ok, taggings} ->
        socket |> assign(:variant_data, %{data | sorting: sorting, taggings: taggings})

      {:error, _error} ->
        socket
    end
  end
end
