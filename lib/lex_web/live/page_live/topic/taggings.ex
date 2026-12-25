defmodule LexWeb.PageLive.Topic.Taggings do
  use LexWeb, :live_view
  use LiveDelegate, path: [:variant_data, :taggings]

  alias Ash.Notifier.Notification
  alias Lex.Items
  alias Lex.Topics.Tagging
  alias Lex.Wiki.Page
  alias LexWeb.Components.IconFor
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Live.Tagging.Sorting
  alias LexWeb.Live.Tagging.TopicTaggings

  def after_load(socket) do
    scope = socket.assigns.scope
    sorting = Sorting.load(scope, socket.assigns.local_settings, :topic_taggings)
    socket = socket |> subscribe_to_taggings() |> delegate_assign(%{})

    with {:ok, socket} <- reload_members(socket, sorting),
         {:ok, socket} <- reload_relevancy(socket, :pages),
         {:ok, socket} <- reload_relevancy(socket, :items) do
      socket
    else
      {:error, error} -> raise error
    end
  end

  @impl true
  def handle_event("sort", %{"by" => by}, socket) do
    current_sorting = socket.assigns.variant_data.taggings.sorting

    with {:ok, sorting} <- Sorting.change(current_sorting, by),
         {:ok, updated} <- reload_members(socket, sorting) do
      {:noreply, Sorting.persist(updated, :topic_taggings, sorting)}
    else
      _error -> {:noreply, socket}
    end
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(
        %Notification{resource: Tagging, data: %{taggable_type: "membership", topic_id: id}},
        %{assigns: %{variant_data: %{resource: %{id: id}}}} = socket
      ) do
    sorting = socket.assigns.variant_data.taggings.sorting
    refresh(socket, reload_members(socket, sorting))
  end

  # A moved rating reaches both topics with the new topic_id.
  def handle_info(%Notification{resource: Tagging, data: %{taggable_type: "page"}}, socket) do
    refresh(socket, reload_relevancy(socket, :pages))
  end

  def handle_info(%Notification{resource: Tagging, data: %{taggable_type: "item"}}, socket) do
    refresh(socket, reload_relevancy(socket, :items))
  end

  def handle_info(%Notification{resource: Page, action: %{name: action}} = notification, socket)
      when action in [:rename, :destroy] do
    refresh_if_listed(socket, :pages, notification.data.id)
  end

  def handle_info(
        %Notification{resource: Items.Item, action: %{name: action}} = notification,
        socket
      )
      when action in [:update, :destroy] do
    refresh_if_listed(socket, :items, notification.data.id)
  end

  def handle_info(_notification, socket), do: {:noreply, socket}

  defp refresh_if_listed(socket, kind, id) do
    groups = socket.assigns.variant_data.taggings[kind]

    if Enum.any?(groups, &(&1.target.id == id)) do
      refresh(socket, reload_relevancy(socket, kind))
    else
      {:noreply, socket}
    end
  end

  slot :inner_block, required: true

  def tabs(assigns) do
    ~H"""
    <div class="overflow-x-auto ">
      <div class="tabs gap-1">
        {render_slot(@inner_block)}
      </div>
    </div>
    """
  end

  attr :name, :string, required: true
  attr :class, :string, default: ""
  attr :checked?, :boolean, default: false

  slot :label, required: true do
    attr :class, :string
  end

  slot :inner_block, required: true

  def tab(assigns) do
    ~H"""
    <label class={[
      "tab bg-transparent has-checked:bg-base-100/30 transition-colors",
      @class
    ]}>
      <input type="radio" name={@name} checked={@checked?} />
      <span :for={label <- @label} class={label[:class]}>
        {render_slot(label)}
      </span>
    </label>

    <div class="sticky start-0 tab-content p-0">
      {render_slot(@inner_block)}
    </div>
    """
  end

  attr :scope, Lex.Scope, required: true
  attr :taggings, :map, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <.tabs>
      <.tab name="topic_taggings_tab" checked? class="pr-1">
        <:label class="small-caps">
          <IconFor.render target="members" />
          <span>Members</span>

          <Components.sort_controls_dropdown
            :if={length(@taggings.members) > 2}
            alpha_label="Name"
            sorting={@taggings.sorting}
            taggings={@taggings.members}
          />
        </:label>

        <TopicTaggings.members members={@taggings.members} scope={@scope} />
      </.tab>

      <.tab name="topic_taggings_tab">
        <:label class="small-caps">
          <IconFor.render target="wiki" />
          <span>Pages</span>
        </:label>
        <.relevancy_section
          groups={@taggings.pages}
          scope={@scope}
          testid="topic-pages"
        />
      </.tab>

      <.tab name="topic_taggings_tab">
        <:label class="small-caps">
          <IconFor.render target="items" />
          <span>Items</span>
        </:label>
        <.relevancy_section
          groups={@taggings.items}
          scope={@scope}
          testid="topic-items"
        />
      </.tab>
    </.tabs>
    """
  end

  attr :groups, :list, required: true
  attr :scope, Lex.Scope, required: true
  attr :testid, :string, required: true

  defp relevancy_section(assigns) do
    ~H"""
    <section :if={@groups != []} class="bg-card p-4" data-testid={@testid}>
      <TopicTaggings.relevancy_list groups={@groups} scope={@scope} />
    </section>
    """
  end

  defp subscribe_to_taggings(socket) do
    subscription = Tagging.pub_sub_topic(socket.assigns.variant_data.resource)
    previous = socket.assigns[:topic_taggings_subscription]

    if connected?(socket) && subscription != previous do
      if previous do
        Phoenix.PubSub.unsubscribe(Lex.PubSub, previous)
      else
        Items.subscribe(socket.assigns.scope.space.id)
      end

      Phoenix.PubSub.subscribe(Lex.PubSub, subscription)
      assign(socket, :topic_taggings_subscription, subscription)
    else
      socket
    end
  end

  defp reload_members(socket, sorting) do
    scope = socket.assigns.scope
    data = socket.assigns.variant_data

    with {:ok, member_taggings} <- Tagging.present_for_topic(data.resource, sorting, scope: scope) do
      {:ok,
       socket |> delegate_assign(:members, member_taggings) |> delegate_assign(:sorting, sorting)}
    end
  end

  defp reload_relevancy(socket, kind) do
    topic = socket.assigns.variant_data.resource
    scope = socket.assigns.scope

    with {:ok, groups} <- Tagging.Relevancy.for_topic(topic, kind, scope) do
      {:ok, delegate_assign(socket, kind, groups)}
    end
  end

  defp refresh(_socket, {:ok, updated}), do: {:noreply, updated}
  defp refresh(socket, {:error, _error}), do: {:noreply, socket}
end
