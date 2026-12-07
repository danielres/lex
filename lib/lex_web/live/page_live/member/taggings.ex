defmodule LexWeb.PageLive.Member.Taggings do
  use LexWeb, :live_view
  use LiveDelegate, path: [:variant_data, :taggings]

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Topics
  alias LexWeb.Layouts
  alias LexWeb.Live.Tagging

  def load(scope, member, local_settings) do
    sorting = Tagging.Sorting.load(scope, local_settings, :member_taggings)

    with {:ok, taggings} <- scope |> Topics.Tagging.profile(member, sorting) do
      {:ok, %{form: nil, list: taggings, sorting: sorting}}
    end
  end

  def after_load(socket) do
    if Phoenix.LiveView.connected?(socket),
      do: socket |> replace_subscription(),
      else: socket
  end

  @impl true
  def handle_info(
        %Notification{resource: Topics.Tagging, data: %{taggable_id: taggable_id}},
        socket
      ) do
    data = socket.assigns.variant_data
    member = data.resource
    sorting = data.taggings.sorting

    socket =
      if taggable_id == member.id do
        socket |> reload(sorting)
      else
        socket
      end

    {:noreply, socket}
  end

  def handle_info(_notification, socket), do: {:noreply, socket}

  @impl true
  def handle_event("sort", %{"by" => by}, socket) do
    sorting = socket.assigns.variant_data.taggings.sorting

    socket =
      case Tagging.Sorting.change(sorting, by) do
        {:ok, sorting} ->
          socket
          |> reload(sorting)
          |> Tagging.Sorting.persist(:member_taggings, sorting)

        :error ->
          socket
      end

    {:noreply, socket}
  end

  def handle_event("start", _params, socket) do
    scope = socket.assigns.scope
    data = socket.assigns.variant_data

    socket =
      case Ash.read(Topics.Topic, scope: scope) do
        {:ok, topics} ->
          tagged_topics = tagged_topic_ids(data.taggings.list, scope.membership.id)
          topics = Enum.reject(topics, &MapSet.member?(tagged_topics, &1.id))
          form = Tagging.ProfileForm.build(topics, own_profile?(scope, data.resource))
          socket |> delegate_assign(:form, form)

        {:error, _error} ->
          Toast.put_toast(socket, :error, "Could not load topics")
      end

    {:noreply, socket}
  end

  def handle_event("start_edit", %{"id" => id}, socket) do
    scope = socket.assigns.scope
    data = socket.assigns.variant_data

    socket =
      with %Topics.Tagging{} = tagging <- find_tagging(data.taggings.list, id),
           true <- Ash.can?({tagging, :update}, scope) do
        form =
          [tagging.topic]
          |> Tagging.ProfileForm.build(own_profile?(scope, data.resource))
          |> Tagging.ProfileForm.with_params(tagging)
          |> Map.put(:tagging_id, tagging.id)

        socket |> delegate_assign(:form, form)
      else
        _ -> socket
      end

    {:noreply, socket}
  end

  def handle_event(
        "validate",
        %{"tagging" => params},
        %{assigns: %{variant_data: %{taggings: %{form: %{} = form}}}} = socket
      ) do
    socket = socket |> delegate_assign(:form, Tagging.ProfileForm.with_params(form, params))

    {:noreply, socket}
  end

  def handle_event("cancel", _params, socket) do
    socket = socket |> delegate_assign(:form, nil)

    {:noreply, socket}
  end

  def handle_event(
        "save",
        %{"tagging" => params},
        %{assigns: %{variant_data: %{taggings: %{form: %{} = form}}}} = socket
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
          |> delegate_assign(:form, nil)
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

  def handle_event("remove", params, socket) do
    data = socket.assigns.variant_data
    id = params["id"] || data.taggings.form[:tagging_id]
    tagging = find_tagging(data.taggings.list, id)
    socket = if tagging, do: socket |> remove_tagging(tagging), else: socket

    {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  attr :member, Membership, required: true
  attr :scope, Lex.Scope, required: true
  attr :taggings, :map, required: true

  @impl true
  def render(assigns) do
    taggings = assigns.taggings
    own_profile? = own_profile?(assigns.scope, assigns.member)

    assigns =
      assigns
      |> assign(:form, taggings.form)
      |> assign(:own_profile?, own_profile?)
      |> assign(:profile_taggings, taggings.list)
      |> assign(:sorting, taggings.sorting)

    ~H"""
    <section class="space-y-2">
      <div class="flex justify-end gap-1">
        <Tagging.Components.sort_controls_dropdown
          event={event("sort")}
          sorting={@sorting}
          taggings={@profile_taggings.groups}
        />

        <Layouts.action_button
          :if={is_nil(@form)}
          data-testid={if @own_profile?, do: "assessment-start", else: "endorsement-start"}
          icon="hero-plus-micro"
          phx-click={event("start")}
          title={if @own_profile?, do: "Add assessment", else: "Endorse"}
        />

        <Layouts.action_button
          :if={@form}
          data-testid="assessment-cancel"
          icon="hero-x-mark-micro"
          phx-click={event("cancel")}
          title="Cancel"
        />
      </div>

      <div id="taggings-form" phx-hook="AutoAnimate">
        <Tagging.ProfileForm.render
          :if={@form}
          event_prefix={event("")}
          form={@form}
          mode={if @form[:tagging_id], do: :edit_tagging, else: :add_tagging}
          class="bg-base-300 p-4"
        />
      </div>

      <Tagging.ProfileTaggings.render
        :if={@profile_taggings.groups != []}
        scope={@scope}
        taggings={@profile_taggings}
      >
        <:assessment_actions :let={group} :if={is_nil(@form) and @own_profile?}>
          <Layouts.action_button
            :if={group.self_assessment}
            class="btn-xs"
            data-testid="assessment-edit"
            icon="hero-pencil-micro"
            phx-click={event("start_edit")}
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
            phx-click={event("start_edit")}
            phx-value-id={entry.endorsement.id}
            title={"Edit #{entry.topic.name} endorsement"}
          />
          <button
            :if={@own_profile?}
            aria-label={"Remove #{entry.topic.name} endorsement"}
            class="btn btn-circle btn-ghost btn-xs hover:btn-error"
            data-confirm="Remove this endorsement from your profile?"
            data-testid="endorsement-remove"
            phx-click={event("remove")}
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

  defp event(name), do: "variant:taggings:" <> name

  defp own_profile?(scope, member), do: scope.membership.id == member.id

  defp replace_subscription(socket) do
    member = socket.assigns.variant_data.resource
    subscription = Topics.Tagging.pub_sub_topic(member)
    previous_subscription = socket.assigns[:member_taggings_subscription]

    if previous_subscription, do: Phoenix.PubSub.unsubscribe(Lex.PubSub, previous_subscription)
    Phoenix.PubSub.subscribe(Lex.PubSub, subscription)
    socket |> assign(:member_taggings_subscription, subscription)
  end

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

  defp remove_tagging(socket, tagging) do
    scope = socket.assigns.scope
    label = if Topics.Tagging.self_assessment?(tagging), do: "Assessment", else: "Endorsement"

    case Topics.Tagging.remove(tagging, scope: scope) do
      {:ok, _tagging} ->
        socket
        |> delegate_assign(:form, nil)
        |> Toast.put_toast(:info, "#{label} removed")

      {:error, _error} ->
        Toast.put_toast(socket, :error, "Could not remove #{String.downcase(label)}")
    end
  end

  defp reload(socket, sorting) do
    scope = socket.assigns.scope
    data = socket.assigns.variant_data

    case scope |> Topics.Tagging.profile(data.resource, sorting) do
      {:ok, taggings} ->
        socket
        |> delegate_assign(:sorting, sorting)
        |> delegate_assign(:list, taggings)

      {:error, _error} ->
        socket
    end
  end
end
