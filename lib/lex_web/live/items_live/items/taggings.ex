defmodule LexWeb.ItemsLive.Items.Taggings do
  use LexWeb, :live_view
  use LiveDelegate, path: [:items, :taggings]

  alias Ash.Notifier.Notification
  alias Lex.Topics.Tagging
  alias Lex.Topics.Tagging.ItemTaggings
  alias Lex.Topics.Topic
  alias LexWeb.ItemsLive.Items.Taggings.Compact
  alias LexWeb.ItemsLive.Items.Taggings.Expanded
  alias LexWeb.ItemsLive.Items.Taggings.Form
  alias Phoenix.PubSub

  require Logger

  @topic_updates "topics:topics"

  def event(name), do: delegate_event(name)

  def on_mount(_params, _session, socket), do: reset(socket)

  defp reset(socket) do
    delegate_assign(socket, %{
      subscription: nil,
      expanded?: false,
      form: nil,
      groups: [],
      authors: %{}
    })
  end

  def open(socket, item) do
    subscription = Tagging.pub_sub_topic(item)

    if socket.assigns.items.taggings.subscription == subscription do
      socket
    else
      socket |> close() |> subscribe(subscription) |> reload()
    end
  end

  defp subscribe(socket, subscription) do
    if connected?(socket) do
      PubSub.subscribe(Lex.PubSub, @topic_updates)
      PubSub.subscribe(Lex.PubSub, subscription)
    end

    delegate_assign(socket, :subscription, subscription)
  end

  def close(socket) do
    subscription = socket.assigns.items.taggings.subscription

    if subscription && connected?(socket) do
      PubSub.unsubscribe(Lex.PubSub, subscription)
      PubSub.unsubscribe(Lex.PubSub, @topic_updates)
    end

    reset(socket)
  end

  @impl true
  def handle_info(
        %Notification{resource: Tagging, data: %{taggable_type: "item", taggable_id: id}},
        %{assigns: %{items: %{record: %{id: id}}}} = socket
      ),
      do: {:noreply, reload(socket)}

  def handle_info(%Notification{resource: Topic, data: %{space_id: space_id}}, socket) do
    if socket.assigns.items.record && socket.assigns.scope.space.id == space_id,
      do: {:noreply, reload(socket)},
      else: {:noreply, socket}
  end

  def handle_info(%Notification{}, socket), do: {:noreply, socket}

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
        delegate_assign(socket, :form, Form.build(topics))

      {:error, _error} ->
        Toast.put_toast(socket, :error, "Could not load topics")
    end
  end

  defp handle_expanded_event(socket, "edit", %{"id" => id}) do
    groups = socket.assigns.items.taggings.groups
    membership_id = socket.assigns.scope.membership.id

    case find_own_tagging(groups, id, membership_id) do
      nil -> socket
      tagging -> delegate_assign(socket, :form, Form.edit(tagging))
    end
  end

  defp handle_expanded_event(socket, "cancel", _params), do: hide_controls(socket)

  defp handle_expanded_event(socket, "change", %{"tagging" => params}) when is_map(params) do
    if form = socket.assigns.items.taggings.form,
      do: delegate_assign(socket, :form, Form.with_params(form, params)),
      else: socket
  end

  defp handle_expanded_event(socket, "save", %{"tagging" => params}) when is_map(params) do
    if form = socket.assigns.items.taggings.form do
      {topic_id, relevancy} = Form.values(form, params)

      case ItemTaggings.set(
             socket.assigns.items.record,
             topic_id,
             relevancy,
             socket.assigns.scope
           ) do
        {:ok, _tagging} ->
          socket
          |> hide_controls()
          |> reload()

        {:error, error} ->
          Logger.error("Could not save item tagging: #{Exception.format_banner(:error, error)}")

          socket
          |> delegate_assign(:form, Form.with_params(form, params))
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

  defp find_own_tagging(groups, id, membership_id) do
    Enum.find_value(groups, fn group ->
      Enum.find(group.taggings, &(&1.id == id and &1.tagged_by_membership_id == membership_id))
    end)
  end

  defp reload(socket) do
    case ItemTaggings.list(socket.assigns.items.record, socket.assigns.scope) do
      {:ok, %{groups: groups, authors: authors}} ->
        socket |> delegate_assign(:groups, groups) |> delegate_assign(:authors, authors)

      {:error, _error} ->
        Toast.put_toast(socket, :error, "Could not load topic ratings")
    end
  end

  attr :data, :map, required: true
  attr :scope, Lex.Scope, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <div class={[
      "transition",
      "py-2",
      "border-b border-base-content/10",
      @data.expanded? && "bg-base-300"
    ]}>
      <div
        phx-hook="AutoAnimate"
        id="item-topics-panel"
        class={[
          "relative",
          "container",
          "py-3"
        ]}
      >
        <div class="flex justify-end">
          <div class={[
            "flex gap-2",
            "-mt-1",
            if(@data.expanded?, do: "mb-3", else: "-mb-8")
          ]}>
            <.button_add :if={@data.expanded?} />
            <.button_toggle expanded?={@data.expanded?} />
          </div>
        </div>

        <%= if @data.expanded? do %>
          <Expanded.render data={@data} scope={@scope} />
        <% else %>
          <Compact.render groups={@data.groups} scope={@scope} />
        <% end %>
      </div>
    </div>
    """
  end

  attr :expanded?, :boolean, required: true

  defp button_toggle(assigns) do
    ~H"""
    <Layouts.action_button
      active?={@expanded?}
      class="ml-auto"
      data-testid="item-taggings-toggle"
      icon={if @expanded?, do: "hero-x-mark-micro", else: "hero-tag-micro"}
      phx-click={delegate_event("toggle")}
      title={if @expanded?, do: "Collapse topic ratings", else: "Expand topic ratings"}
      aria-expanded={to_string(@expanded?)}
    />
    """
  end

  defp button_add(assigns) do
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
end
