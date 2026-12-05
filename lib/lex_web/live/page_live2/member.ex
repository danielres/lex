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

  def can_edit?(scope, %{member: member}), do: scope |> Membership.can_edit_page?(member)

  def prepare_page(scope, %{member: member} = data) do
    if scope |> can_edit?(data),
      do: scope |> Page.description(member),
      else: {:error, :editing_not_permitted}
  end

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
           member: member,
           sorting: sorting,
           taggings: taggings
         }
       }}
    end
  end

  def after_load(socket) do
    member = socket.assigns.variant_data.member
    subscription = Topics.Tagging.pub_sub_topic(member)
    previous_subscription = socket.assigns[:member_taggings_subscription]

    if Phoenix.LiveView.connected?(socket) && previous_subscription != subscription do
      if previous_subscription, do: Phoenix.PubSub.unsubscribe(Lex.PubSub, previous_subscription)
      Phoenix.PubSub.subscribe(Lex.PubSub, subscription)
      socket |> assign(:member_taggings_subscription, subscription)
    else
      socket
    end
  end

  def handle_info(
        %Notification{
          resource: Topics.Tagging,
          data: %{taggable_type: "membership", taggable_id: id}
        },
        %{assigns: %{variant_data: %{member: %Membership{id: id}, sorting: sorting}}} = socket
      ) do
    socket = socket |> reload_taggings(sorting)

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

  def handle_event(
        "tagging:start",
        _params,
        %{assigns: %{live_action: :show, variant_data: %{tagging_form: nil}}} = socket
      ) do
    %{scope: scope, variant_data: data} = socket.assigns

    socket =
      case Ash.read(Topics.Topic, scope: scope) do
        {:ok, topics} ->
          tagging_ids = tagging_ids_by_topic(data.taggings, scope.membership.id)
          topics = Enum.reject(topics, &Map.has_key?(tagging_ids, &1.id))
          form = Form.build(topics, own_profile?(scope, data.member))
          socket |> put_tagging_form(form)

        {:error, _error} ->
          Toast.put_toast(socket, :error, "Could not load topics")
      end

    {:noreply, socket}
  end

  def handle_event(
        "tagging:start_edit",
        %{"topic-id" => topic_id},
        %{assigns: %{live_action: :show, variant_data: %{tagging_form: nil}}} = socket
      ) do
    %{scope: scope, variant_data: data} = socket.assigns

    socket =
      with true <- own_profile?(scope, data.member),
           %{topic: topic, self_assessment: assessment} <-
             assessment_group(data.taggings, topic_id) do
        form =
          [topic]
          |> Form.build(true)
          |> Form.with_params(assessment)
          |> Map.put(:tagging_id, assessment.id)

        socket |> put_tagging_form(form)
      else
        _ -> socket
      end

    {:noreply, socket}
  end

  def handle_event(
        "tagging:validate",
        %{"tagging" => params},
        %{assigns: %{live_action: :show, variant_data: %{tagging_form: %{} = form}}} = socket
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
        %{assigns: %{live_action: :show, variant_data: %{tagging_form: %{} = form}}} = socket
      ) do
    %{scope: scope, variant_data: data} = socket.assigns
    topic_id = params["topic_id"]
    topic = Enum.find(form.topics, &(&1.id == topic_id))
    tagging_ids = tagging_ids_by_topic(data.taggings, scope.membership.id)
    label = if form.own_profile?, do: "Assessment", else: "Endorsement"

    socket =
      with %Topics.Topic{} <- topic,
           true <- form[:tagging_id] == tagging_ids[topic_id],
           {:ok, content} <- tagging_content(params, form.own_profile?),
           {:ok, %Topics.Tagging{}} <-
             Topics.Tagging.set(data.member, topic, scope.membership, content, scope: scope) do
        socket
        |> put_tagging_form(nil)
        |> Toast.put_toast(:info, "#{label} saved")
      else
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

  def handle_event(
        "tagging:remove",
        %{"topic-id" => topic_id},
        %{
          assigns: %{live_action: :show, variant_data: %{tagging_form: %{tagging_id: id}}}
        } = socket
      ) do
    %{scope: scope, variant_data: data} = socket.assigns

    socket =
      with true <- own_profile?(scope, data.member),
           %{self_assessment: %Topics.Tagging{id: ^id} = assessment} <-
             assessment_group(data.taggings, topic_id),
           {:ok, _assessment} <- Topics.Tagging.remove(assessment, scope: scope) do
        socket
        |> put_tagging_form(nil)
        |> Toast.put_toast(:info, "Assessment removed")
      else
        _error -> Toast.put_toast(socket, :error, "Could not remove assessment")
      end

    {:noreply, socket}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  attr :scope, Lex.Scope, required: true

  def crumbs(assigns) do
    ~H"""
    <.link navigate={Path.members(@scope)} class="clickable">Members</.link>
    """
  end

  attr :variant_data, :map, required: true

  def info(assigns) do
    ~H"""
    <div>Member for: {Time.relative(@variant_data.member.inserted_at)}</div>
    """
  end

  attr :live_action, :atom, required: true
  attr :scope, Lex.Scope, required: true
  attr :variant_data, :map, required: true
  slot :editor, required: true

  def body(assigns) do
    own_profile? = own_profile?(assigns.scope, assigns.variant_data.member)
    show_tagging_actions? = assigns.live_action == :show
    editing_tagging? = match?(%{tagging_id: _}, assigns.variant_data.tagging_form)

    assigns =
      assigns
      |> assign(:own_profile?, own_profile?)
      |> assign(:show_tagging_actions?, show_tagging_actions?)
      |> assign(:editing_tagging?, editing_tagging?)

    ~H"""
    <div class="space-y-4">
      <Avatar.render for={@variant_data.member} size="2xl" />

      <section
        :if={
          @live_action not in [:editing, :revisions] and
            (@show_tagging_actions? or @variant_data.taggings.groups != [])
        }
        class="space-y-2"
      >
        <div :if={@show_tagging_actions?} class="flex justify-end">
          <Layouts.action_button
            :if={is_nil(@variant_data.tagging_form)}
            data-testid={if @own_profile?, do: "assessment-start", else: "endorsement-start"}
            icon="hero-plus-micro"
            phx-click="variant:tagging:start"
            title={if @own_profile?, do: "Add assessment", else: "Endorse"}
          />
          <button
            :if={@variant_data.tagging_form}
            class="btn btn-ghost"
            data-testid="assessment-cancel"
            phx-click="variant:tagging:cancel"
            type="button"
          >
            Cancel
          </button>
        </div>
        <Form.render
          :if={@show_tagging_actions? and @variant_data.tagging_form}
          event_prefix="variant:tagging:"
          form={@variant_data.tagging_form}
          mode={if @editing_tagging?, do: :edit_tagging, else: :add_tagging}
        />
        <Tagging.Components.sort_controls
          :if={@variant_data.taggings.groups != []}
          alpha_label="Topic name"
          event="variant:sort_topics"
          sorting={@variant_data.sorting}
        />
        <Tagging.ProfileTaggings.render
          :if={@variant_data.taggings.groups != []}
          scope={@scope}
          taggings={@variant_data.taggings}
        >
          <:assessment_actions :let={group} :if={@show_tagging_actions? and @own_profile?}>
            <Layouts.action_button
              :if={group.self_assessment && is_nil(@variant_data.tagging_form)}
              data-testid="assessment-edit"
              icon="hero-pencil-micro"
              phx-click="variant:tagging:start_edit"
              phx-value-topic-id={group.topic.id}
              title={"Edit #{group.topic.name} assessment"}
            />
          </:assessment_actions>
        </Tagging.ProfileTaggings.render>
      </section>

      <div
        :if={@editor != []}
        class={[
          "description-editor",
          @live_action not in [:editing, :revisions] && "max-h-64 overflow-y-auto"
        ]}
      >
        {render_slot(@editor)}
      </div>
    </div>
    """
  end

  defp own_profile?(scope, member), do: scope.membership.id == member.id

  defp tagging_ids_by_topic(taggings, author_id) do
    for group <- taggings.groups,
        tagging = tagging_by(group, author_id),
        into: %{},
        do: {group.topic.id, tagging.id}
  end

  defp tagging_by(%{self_assessment: %{tagged_by_membership_id: id} = assessment}, id),
    do: assessment

  defp tagging_by(group, author_id),
    do: Enum.find(group.endorsements, &(&1.tagged_by_membership_id == author_id))

  defp assessment_group(taggings, topic_id) do
    Enum.find(taggings.groups, &(&1.topic.id == topic_id and not is_nil(&1.self_assessment)))
  end

  defp tagging_content(params, false) do
    text = params["text"] || ""

    with true <- is_binary(text) do
      if String.trim(text) == "",
        do: {:error, :empty},
        else: {:ok, %{dimensions: %{}, text: text}}
    end
  end

  defp tagging_content(params, true) do
    text = params["text"] || ""

    with {:ok, interest} when is_integer(interest) <-
           Ash.Type.cast_input(:integer, params["interest"]),
         {:ok, experience} when is_integer(experience) <-
           Ash.Type.cast_input(:integer, params["experience"]),
         true <- is_binary(text) do
      if interest == 0 and experience == 0 and String.trim(text) == "" do
        {:error, :empty}
      else
        {:ok, %{dimensions: %{"interest" => interest, "experience" => experience}, text: text}}
      end
    end
  end

  defp put_tagging_form(socket, form) do
    socket |> update(:variant_data, &%{&1 | tagging_form: form})
  end

  defp reload_taggings(socket, sorting) do
    %{scope: scope, variant_data: data} = socket.assigns

    case scope |> Topics.Tagging.profile(data.member, sorting) do
      {:ok, taggings} ->
        socket |> assign(:variant_data, %{data | sorting: sorting, taggings: taggings})

      {:error, _error} ->
        socket
    end
  end
end
