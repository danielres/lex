defmodule LexWeb.ItemsLive.Items.Taggings do
  use LexWeb, :live_view
  use LiveDelegate, path: [:items, :taggings]

  alias Ash.Notifier.Notification
  alias Lex.Topics.Dimensions
  alias Lex.Topics.Tagging
  alias Lex.Topics.Tagging.ItemTaggings
  alias Lex.Topics.Topic
  alias LexWeb.ItemsLive.Items.Taggings.Form
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Router.Path

  require Logger

  @topic_updates "topics:topics"

  def on_mount(_params, _session, socket) do
    delegate_assign(socket, %{item_id: nil, expanded?: false, form: nil, groups: [], authors: %{}})
  end

  def open(socket, item) do
    current_id = socket.assigns.items.taggings.item_id

    if current_id == item.id do
      socket
    else
      if connected?(socket) do
        if current_id,
          do: Phoenix.PubSub.unsubscribe(Lex.PubSub, "topics:taggings:item:#{current_id}")

        unless current_id, do: Phoenix.PubSub.subscribe(Lex.PubSub, @topic_updates)
        Phoenix.PubSub.subscribe(Lex.PubSub, Tagging.pub_sub_topic(item))
      end

      socket
      |> delegate_assign(%{
        item_id: item.id,
        expanded?: false,
        form: nil,
        groups: [],
        authors: %{}
      })
      |> reload()
    end
  end

  def close(socket) do
    if id = socket.assigns.items.taggings.item_id do
      if connected?(socket) do
        Phoenix.PubSub.unsubscribe(Lex.PubSub, "topics:taggings:item:#{id}")
        Phoenix.PubSub.unsubscribe(Lex.PubSub, @topic_updates)
      end

      on_mount(nil, nil, socket)
    else
      socket
    end
  end

  @impl true
  def handle_info(
        %Notification{resource: Tagging, data: %{taggable_type: "item", taggable_id: id}},
        socket
      ) do
    if socket.assigns.items.taggings.item_id == id, do: reload(socket), else: socket
  end

  def handle_info(%Notification{resource: Topic, data: %{space_id: space_id}}, socket) do
    if socket.assigns.items.record && socket.assigns.scope.space.id == space_id,
      do: reload(socket),
      else: socket
  end

  def hide_controls(socket), do: delegate_assign(socket, :form, nil)

  @impl true
  def handle_event("toggle", _params, %{assigns: %{mode: :view}} = socket) do
    expanded? = not socket.assigns.items.taggings.expanded?
    {:noreply, socket |> delegate_assign(:expanded?, expanded?) |> hide_controls()}
  end

  def handle_event(
        event,
        params,
        %{assigns: %{mode: :view, items: %{taggings: %{expanded?: true}}}} = socket
      ) do
    {:noreply, handle_expanded_event(socket, event, params)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp handle_expanded_event(socket, "add", _params) do
    case ItemTaggings.available_topics(socket.assigns.items.taggings.groups, socket.assigns.scope) do
      {:ok, topics} ->
        {options, suggested} = Components.combobox_options(topics)

        set_form(
          socket,
          %{tagging: nil, topics: topics, options: options, suggested: suggested},
          %{
            "topic_id" => "",
            "relevancy" => "1"
          }
        )

      {:error, _error} ->
        Toast.put_toast(socket, :error, "Could not load topics")
    end
  end

  defp handle_expanded_event(socket, "edit", %{"id" => id}) do
    scope = socket.assigns.scope

    case Enum.find_value(socket.assigns.items.taggings.groups, fn group ->
           Enum.find(
             group.taggings,
             &(&1.id == id and &1.tagged_by_membership_id == scope.membership.id)
           )
         end) do
      nil ->
        socket

      tagging ->
        set_form(socket, %{tagging: tagging}, %{"relevancy" => tagging.dimensions["relevancy"]})
    end
  end

  defp handle_expanded_event(socket, "cancel", _params), do: hide_controls(socket)

  defp handle_expanded_event(socket, "change", %{"tagging" => params}) when is_map(params) do
    if form = socket.assigns.items.taggings.form, do: set_form(socket, form, params), else: socket
  end

  defp handle_expanded_event(socket, "save", %{"tagging" => params}) when is_map(params) do
    if form = socket.assigns.items.taggings.form do
      topic_id = if form.tagging, do: form.tagging.topic_id, else: params["topic_id"]

      case ItemTaggings.set(
             socket.assigns.items.record,
             topic_id,
             params["relevancy"],
             socket.assigns.scope
           ) do
        {:ok, _tagging} ->
          socket
          |> hide_controls()
          |> reload()

        {:error, error} ->
          Logger.error("Could not save item tagging: #{Exception.format_banner(:error, error)}")

          socket
          |> set_form(form, params)
          |> Toast.put_toast(:error, "Could not save your rating")
      end
    else
      socket
    end
  end

  defp handle_expanded_event(socket, "remove", _params) do
    case socket.assigns.items.taggings.form do
      %{tagging: %Tagging{} = tagging} ->
        case ItemTaggings.remove(socket.assigns.items.record, tagging, socket.assigns.scope) do
          {:ok, _tagging} -> socket |> hide_controls() |> reload()
          {:error, _error} -> Toast.put_toast(socket, :error, "Could not remove your rating")
        end

      _other ->
        socket
    end
  end

  defp handle_expanded_event(socket, _event, _params), do: socket

  defp reload(socket) do
    case ItemTaggings.list(socket.assigns.items.record, socket.assigns.scope) do
      {:ok, %{groups: groups, authors: authors}} ->
        socket |> delegate_assign(:groups, groups) |> delegate_assign(:authors, authors)

      {:error, _error} ->
        Toast.put_toast(socket, :error, "Could not load topic ratings")
    end
  end

  defp set_form(socket, form, params) do
    delegate_assign(socket, :form, Map.put(form, :data, to_form(params, as: :tagging)))
  end

  attr :data, :map, required: true

  def button_toggle(assigns) do
    ~H"""
    <Layouts.action_button
      active?={@data.expanded?}
      class="ml-auto"
      data-testid="item-taggings-toggle"
      icon={if @data.expanded?, do: "hero-x-mark-micro", else: "hero-tag-micro"}
      phx-click={delegate_event("toggle")}
      title={if @data.expanded?, do: "Collapse topic ratings", else: "Expand topic ratings"}
      aria-expanded={to_string(@data.expanded?)}
    />
    """
  end

  attr :data, :map, required: true
  attr :scope, Lex.Scope, required: true

  def compact(assigns) do
    ~H"""
    <div class="flex flex-wrap gap-x-4 sm:gap-x-8 gap-y-1.5 mr-10">
      <.link
        :for={group <- @data.groups}
        class="clickable w-22 sm:w-28 max-w-full pb-1 flex flex-col text-[12px]"
        navigate={Path.to(@scope, group.topic)}
        title={group.topic.name}
      >
        <span class="truncate font-semibold clickable uppercase">{group.topic.name}</span>
        <Components.dimension
          dimension={relevancy()}
          level={group.average_relevancy}
          show_value?={false}
          class="w-full h-1"
        />
      </.link>
    </div>
    """
  end

  attr :data, :map, required: true

  def button_add(assigns) do
    ~H"""
    <Layouts.action_button
      active?={false}
      class=""
      icon="hero-plus-micro"
      phx-click={delegate_event("add")}
      title="Add topic"
    />
    """
  end

  attr :data, :map, required: true
  attr :scope, Lex.Scope, required: true

  def expanded(assigns) do
    ~H"""
    <section :if={@data.expanded?} class="space-y-8" data-testid="item-taggings">
      <Form.render :if={@data.form} form={@data.form} />

      <Components.cards>
        <Components.card :for={group <- @data.groups} id={"item-topic-#{group.topic.id}"}>
          <:title>
            <.link class="clickable" navigate={Path.to(@scope, group.topic)}>{group.topic.name}</.link>
          </:title>

          <Components.member_rows>
            <Components.member_row
              :for={tagging <- group.taggings}
              scope={@scope}
              author={@data.authors[tagging.tagged_by_membership_id]}
            >
              <:action_buttons :if={
                is_nil(@data.form) and tagging.tagged_by_membership_id == @scope.membership.id
              }>
                <Layouts.action_button
                  icon="hero-pencil-mini"
                  phx-click={delegate_event("edit")}
                  phx-value-id={tagging.id}
                  data-testid="item-tagging-edit"
                  title="Edit relevancy"
                />
              </:action_buttons>

              <Components.dimension
                class="w-24 h-2 mt-1"
                dimension={relevancy()}
                level={tagging.dimensions["relevancy"]}
                show_value?={false}
              />
            </Components.member_row>
          </Components.member_rows>
        </Components.card>
      </Components.cards>
    </section>
    """
  end

  defp relevancy, do: Dimensions.get!("item", "relevancy")
end
