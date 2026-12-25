defmodule LexWeb.PageLive.Topic.Taggings do
  use LexWeb, :live_view
  use LiveDelegate, path: [:variant_data, :taggings]

  alias Ash.Notifier.Notification
  alias Lex.Items
  alias Lex.Topics.Tagging
  alias Lex.Wiki.Page
  alias LexWeb.Components.IconFor
  alias LexWeb.Components.Tabs
  alias LexWeb.Live.Tagging.Components
  alias LexWeb.Live.Tagging.Sorting
  alias LexWeb.Live.Tagging.TopicTaggings

  def after_load(socket) do
    scope = socket.assigns.scope
    sorting = Sorting.load(scope, socket.assigns.local_settings, :topic_taggings)
    socket = socket |> subscribe_to_taggings() |> delegate_assign(%{selected_tab: nil})

    with {:ok, socket} <- reload_members(socket, sorting),
         {:ok, socket} <- reload_relevancy(socket, :pages),
         {:ok, socket} <- reload_relevancy(socket, :items) do
      ensure_selected_tab(socket)
    else
      {:error, error} -> raise error
    end
  end

  @impl true
  def handle_event("select_tab", %{"tab" => key}, socket) do
    tabs = available_tabs(socket.assigns.variant_data.taggings)

    case Enum.find(tabs, &(to_string(&1) == key)) do
      nil -> {:noreply, socket}
      tab -> {:noreply, delegate_assign(socket, :selected_tab, tab)}
    end
  end

  def handle_event("sort", %{"by" => by}, socket) do
    current_sorting = socket.assigns.variant_data.taggings.sorting

    with {:ok, sorting} <- Sorting.change(current_sorting, by),
         {:ok, updated} <- reload_members(socket, sorting) do
      {:noreply, updated |> ensure_selected_tab() |> Sorting.persist(:topic_taggings, sorting)}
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

  defp available_tabs(taggings) do
    Enum.filter([:members, :pages, :items], &(taggings[&1] != []))
  end

  defp ensure_selected_tab(socket) do
    taggings = socket.assigns.variant_data.taggings
    tabs = available_tabs(taggings)

    if taggings.selected_tab in tabs do
      socket
    else
      delegate_assign(socket, :selected_tab, List.first(tabs))
    end
  end

  attr :scope, Lex.Scope, required: true
  attr :taggings, :map, required: true

  @impl true
  def render(assigns) do
    assigns =
      assigns
      |> assign(:tabs, available_tabs(assigns.taggings))
      |> assign(:tab_attrs, %{class: "small-caps", "phx-click": "variant:taggings:select_tab"})

    ~H"""
    <Tabs.render :if={@tabs != []} id="topic-taggings-tabs" selected={@taggings.selected_tab}>
      <:tabs>
        <Tabs.tab
          :if={:members in @tabs}
          active?={@taggings.selected_tab == :members}
          data-testid="topic-tab-members"
          phx-value-tab="members"
          {@tab_attrs}
        >
          <IconFor.render target="members" /> Members
          <:action :if={length(@taggings.members) > 2} id="topic-taggings-members-actions">
            <Components.sort_controls_dropdown
              :if={@taggings.selected_tab == :members}
              alpha_label="Name"
              sorting={@taggings.sorting}
              taggings={@taggings.members}
            />
          </:action>
        </Tabs.tab>

        <Tabs.tab
          :if={:pages in @tabs}
          active?={@taggings.selected_tab == :pages}
          data-testid="topic-tab-pages"
          phx-value-tab="pages"
          {@tab_attrs}
        >
          <IconFor.render target="wiki" /> Pages
        </Tabs.tab>

        <Tabs.tab
          :if={:items in @tabs}
          active?={@taggings.selected_tab == :items}
          data-testid="topic-tab-items"
          phx-value-tab="items"
          {@tab_attrs}
        >
          <IconFor.render target="items" /> Items
        </Tabs.tab>
      </:tabs>

      <TopicTaggings.members
        :if={@taggings.selected_tab == :members}
        members={@taggings.members}
        scope={@scope}
      />

      <section
        :if={@taggings.selected_tab in [:pages, :items]}
        class="bg-card p-4"
        data-testid={"topic-#{@taggings.selected_tab}"}
      >
        <TopicTaggings.relevancy_list groups={@taggings[@taggings.selected_tab]} scope={@scope} />
      </section>
    </Tabs.render>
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

  defp refresh(_socket, {:ok, updated}), do: {:noreply, ensure_selected_tab(updated)}
  defp refresh(socket, {:error, _error}), do: {:noreply, socket}
end
