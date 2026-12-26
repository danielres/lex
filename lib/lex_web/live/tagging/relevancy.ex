defmodule LexWeb.Live.Tagging.Relevancy do
  use LexWeb, :live_view
  use LiveDelegate, path: [:relevancy]

  alias __MODULE__, as: This
  alias Ash.Notifier.Notification
  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias Phoenix.PubSub

  require Logger

  def event(name), do: delegate_event(name)

  def on_mount(_params, _session, socket), do: delegate_assign(socket, initial_state())

  defp initial_state do
    %{
      target: nil,
      expanded?: false,
      can_rate?: false,
      form: nil,
      groups: [],
      authors: %{}
    }
  end

  def open(socket, target) do
    socket = reset(socket)

    if connected?(socket) do
      PubSub.subscribe(Lex.PubSub, Tagging.pub_sub_topic(target))
    end

    socket |> delegate_assign(:target, target) |> reload()
  end

  def reset(%{assigns: %{relevancy: %{target: nil}}} = socket), do: socket

  def reset(socket) do
    target = socket.assigns.relevancy.target

    if connected?(socket) do
      PubSub.unsubscribe(Lex.PubSub, Tagging.pub_sub_topic(target))
    end

    delegate_assign(socket, initial_state())
  end

  @impl true
  def handle_info(
        %Notification{resource: Tagging, data: %{taggable_id: id}},
        %{assigns: %{relevancy: %{target: %{id: id}}}} = socket
      ) do
    {:noreply, reload(socket)}
  end

  def handle_info(
        %Notification{resource: Topic},
        %{assigns: %{relevancy: %{target: %{}}}} = socket
      ) do
    {:noreply, reload(socket)}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  def collapse(socket) do
    socket |> delegate_assign(:expanded?, false) |> hide_controls()
  end

  defp expand(socket) do
    socket = delegate_assign(socket, :expanded?, true)
    data = socket.assigns.relevancy
    if data.can_rate? and data.groups == [], do: load_topic_picker(socket), else: socket
  end

  defp close_form(socket) do
    if socket.assigns.relevancy.groups == [], do: collapse(socket), else: hide_controls(socket)
  end

  defp hide_controls(socket), do: delegate_assign(socket, :form, nil)

  def toggle(%{assigns: %{relevancy: %{target: nil}}} = socket), do: socket

  def toggle(socket) do
    if socket.assigns.relevancy.expanded?, do: collapse(socket), else: expand(socket)
  end

  @impl true
  def handle_event("toggle", _params, socket), do: {:noreply, toggle(socket)}

  def handle_event(
        event,
        params,
        %{assigns: %{relevancy: %{expanded?: true, can_rate?: true}}} = socket
      ) do
    {:noreply, handle_expanded_event(socket, event, params)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp handle_expanded_event(socket, "add", _params), do: load_topic_picker(socket)

  defp handle_expanded_event(socket, "rate", %{"topic_id" => topic_id}) do
    form = socket.assigns.relevancy.form

    if form && form.fixed_topic_id == topic_id do
      close_form(socket)
    else
      open_inline_form(socket, topic_id)
    end
  end

  defp handle_expanded_event(socket, "cancel", _params), do: close_form(socket)

  defp handle_expanded_event(socket, "change", %{"tagging" => params}) when is_map(params) do
    if form = socket.assigns.relevancy.form,
      do: delegate_assign(socket, :form, This.Form.with_params(form, params)),
      else: socket
  end

  defp handle_expanded_event(socket, "save", %{"tagging" => params}) when is_map(params) do
    form = socket.assigns.relevancy.form
    target = socket.assigns.relevancy.target
    scope = socket.assigns.scope

    if form do
      {topic_id, relevancy} = This.Form.values(form, params)

      case Tagging.Relevancy.set(form.tagging || target, topic_id, relevancy, scope) do
        {:ok, _tagging} ->
          hide_controls(socket)

        {:error, error} ->
          Logger.error("Could not save topic rating: #{Exception.format_banner(:error, error)}")

          socket
          |> delegate_assign(:form, This.Form.with_params(form, params))
          |> Toast.put_toast(:error, "Could not save your rating")
      end
    else
      socket
    end
  end

  defp handle_expanded_event(socket, "remove", _params) do
    form = socket.assigns.relevancy.form
    target = socket.assigns.relevancy.target
    scope = socket.assigns.scope

    case form do
      %{tagging: %Tagging{} = tagging} ->
        case Tagging.Relevancy.remove(target, tagging, scope) do
          {:ok, _tagging} -> hide_controls(socket)
          {:error, _error} -> Toast.put_toast(socket, :error, "Could not remove your rating")
        end

      _other ->
        socket
    end
  end

  defp handle_expanded_event(socket, _event, _params), do: socket

  defp reload(socket) do
    target = socket.assigns.relevancy.target
    scope = socket.assigns.scope

    case Tagging.Relevancy.list(target, scope) do
      {:ok, %{groups: groups, authors: authors}} ->
        can_rate? = Ash.can?({Tagging, :set_relevancy}, scope)

        socket
        |> delegate_assign(:can_rate?, can_rate?)
        |> delegate_assign(:groups, groups)
        |> delegate_assign(:authors, authors)
        |> refresh_form()

      {:error, _error} ->
        Toast.put_toast(socket, :error, "Could not load topic ratings")
    end
  end

  defp refresh_form(socket) do
    data = socket.assigns.relevancy
    groups = data.groups
    form = if data.can_rate?, do: data.form
    socket = if data.can_rate?, do: socket, else: hide_controls(socket)

    case form do
      nil when groups == [] -> collapse(socket)
      nil -> socket
      %{fixed_topic_id: nil} -> load_topic_picker(socket, form)
      form -> refresh_inline_form(socket, form)
    end
  end

  defp open_inline_form(socket, topic_id) do
    case own_tagging(socket, topic_id) do
      :missing_topic -> socket
      tagging -> delegate_assign(socket, :form, This.Form.build(topic_id, tagging))
    end
  end

  defp refresh_inline_form(socket, form) do
    current = own_tagging(socket, form.fixed_topic_id)

    case {form.tagging, current} do
      {nil, nil} -> socket
      {%{id: id}, %{id: id}} -> delegate_assign(socket, :form, %{form | tagging: current})
      _changed -> close_form(socket)
    end
  end

  defp own_tagging(socket, topic_id) do
    groups = socket.assigns.relevancy.groups
    membership_id = socket.assigns.scope.membership.id

    case Enum.find(groups, &(&1.topic.id == topic_id)) do
      nil -> :missing_topic
      group -> Enum.find(group.taggings, &(&1.tagged_by_membership_id == membership_id))
    end
  end

  defp load_topic_picker(socket, form \\ This.Form.build()) do
    groups = socket.assigns.relevancy.groups
    scope = socket.assigns.scope

    case Tagging.Relevancy.available_topics(groups, scope) do
      {:ok, topics} ->
        delegate_assign(socket, :form, This.Form.with_topics(form, topics))

      {:error, _error} ->
        socket |> close_form() |> Toast.put_toast(:error, "Could not load topics")
    end
  end

  attr(:data, :map, required: true)
  attr(:scope, Lex.Scope, required: true)

  @impl true
  def render(assigns) do
    {add_form, inline_form} =
      case assigns.data.form do
        %{fixed_topic_id: nil} = form -> {form, nil}
        form -> {nil, form}
      end

    assigns = assign(assigns, add_form: add_form, inline_form: inline_form)

    ~H"""
    <div class={[
      "transition",
      "border-b border-base-content/10",
      !@data.expanded? && @data.groups == [] && "h-0",
      @data.expanded? && "bg-base-300/50 pb-4 pt-2"
    ]}>
      <div
        phx-hook="AutoAnimate"
        id="relevancy-panel"
        class={[
          "relative",
          "container"
        ]}
      >
        <%= if @data.expanded? do %>
          <div class="py-3">
            <div id="relevancy-controls" class="relative" phx-hook="AutoAnimate">
              <%= if @add_form do %>
                <div
                  id="relevancy-add-form"
                  class={[
                    "py-4 px-6 bg-base-300 mb-4 rounded border-2 border-info/50"
                  ]}
                >
                  <This.Form.render form={@add_form} />
                </div>
              <% else %>
                <div :if={@data.can_rate?} id="relevancy-add" class="flex justify-end -mt-1 mb-2">
                  <.button_add />
                </div>
              <% end %>
            </div>
            <This.Expanded.render
              :if={@data.groups != []}
              groups={@data.groups}
              authors={@data.authors}
              can_rate?={@data.can_rate?}
              form={@inline_form}
              scope={@scope}
            />
          </div>
        <% else %>
          <This.Compact.render groups={@data.groups} scope={@scope} />
        <% end %>
      </div>
    </div>
    """
  end

  attr(:class, :string, default: "")
  attr(:data, :map, required: true)

  def render_button(assigns) do
    ~H"""
    <Layouts.action_button
      :if={@data.can_rate? or @data.groups != []}
      active?={@data.expanded?}
      class={@class}
      data-testid="relevancy-toggle"
      icon="hero-tag-micro"
      phx-click={delegate_event("toggle")}
      title={if @data.expanded?, do: "Collapse topic ratings", else: "Relevancy"}
      aria-expanded={to_string(@data.expanded?)}
    />
    """
  end

  defp button_add(assigns) do
    ~H"""
    <Layouts.action_button
      icon="hero-plus-micro"
      phx-click={delegate_event("add")}
      data-testid="relevancy-add"
      title="Add topic"
    />
    """
  end
end
