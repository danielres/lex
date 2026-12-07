defmodule LexWeb.MemberLive.Taggings.Form do
  use LexWeb, :live_view
  use LiveDelegate, path: [:taggings, :form]

  alias Lex.Topics.Tagging
  alias Lex.Topics.Topic
  alias LexWeb.Live.PageEditor
  alias LexWeb.Live.Tagging.MemberForm

  def on_mount(_params, _session, socket) do
    scope = socket.assigns.scope
    topics = Topic |> Ash.read!(scope: scope)
    own_profile? = socket.assigns.taggings.own_profile?

    socket |> delegate_assign(MemberForm.build(topics, own_profile?))
  end

  @impl true
  def handle_event("new", %{"topic-id" => topic_id}, socket) do
    socket = socket |> PageEditor.transition(&select_topic(&1, topic_id))

    {:noreply, socket}
  end

  def handle_event("new", _params, socket) do
    socket =
      socket
      |> PageEditor.transition(fn socket ->
        socket
        |> update_form()
        |> assign(:live_action, :add_tagging)
      end)

    {:noreply, socket}
  end

  def handle_event("edit", %{"id" => tagging_id}, socket) do
    tagging = Tagging |> Ash.get!(tagging_id, scope: socket.assigns.scope)

    socket =
      socket
      |> PageEditor.transition(fn socket ->
        socket
        |> update_form(tagging)
        |> assign(:live_action, :edit_tagging)
      end)

    {:noreply, socket}
  end

  def handle_event("validate", %{"tagging" => params}, socket) do
    selected_topic_id = params["topic_id"]
    current_form = socket.assigns.taggings.form.data
    current_topic_id = current_form |> Phoenix.HTML.Form.input_value(:topic_id)

    socket =
      if selected_topic_id == current_topic_id do
        socket |> update_form(params)
      else
        socket |> select_topic(selected_topic_id)
      end

    {:noreply, socket}
  end

  def handle_event("save", %{"tagging" => params}, socket) do
    profile = socket.assigns.host
    scope = socket.assigns.scope
    tagged_by_membership = socket.assigns.scope.membership
    topic_id = params["topic_id"]
    topics = socket.assigns.taggings.form.topics
    topic = topics |> Enum.find(&(&1.id == topic_id))

    content = %{
      dimensions: dimensions_from_params(params, socket.assigns.taggings.form.own_profile?),
      text: params["text"]
    }

    dbg(profile)

    case Tagging.set(profile, topic, tagged_by_membership, content, scope: scope) do
      {:ok, nil} ->
        socket =
          socket
          |> update_form(params)
          |> assign(:live_action, :add_tagging)
          |> Toast.put_toast(:info, "Topic removed")

        {:noreply, socket}

      {:ok, tagging} ->
        socket =
          socket
          |> update_form(tagging)
          |> assign(:live_action, :edit_tagging)
          |> Toast.put_toast(:info, "Topic saved")

        {:noreply, socket}

      {:error, _error} ->
        {:noreply, Toast.put_toast(socket, :error, "Could not save topic")}
    end
  end

  def handle_event("remove", %{"topic-id" => topic_id}, socket) do
    profile = socket.assigns.host
    scope = socket.assigns.scope
    tagged_by_membership = socket.assigns.scope.membership
    topics = socket.assigns.taggings.form.topics
    topic = topics |> Enum.find(&(&1.id == topic_id))

    case Tagging.remove(profile, topic, tagged_by_membership, scope: scope) do
      {:ok, _tagging} ->
        socket =
          socket
          |> update_form(%{"topic_id" => topic.id})
          |> assign(:live_action, :add_tagging)
          |> Toast.put_toast(:info, "Topic removed")

        {:noreply, socket}

      {:error, _error} ->
        socket = socket |> Toast.put_toast(:error, "Could not remove topic")
        {:noreply, socket}
    end
  end

  defp select_topic(socket, "") do
    socket
    |> update_form()
    |> assign(:live_action, :add_tagging)
  end

  defp select_topic(socket, topic_id) do
    profile = socket.assigns.host
    scope = socket.assigns.scope
    tagged_by_membership = socket.assigns.scope.membership
    topics = socket.assigns.taggings.form.topics
    topic = topics |> Enum.find(&(&1.id == topic_id))

    {:ok, tagging} = Tagging.get(profile, topic, tagged_by_membership, scope: scope)

    case tagging do
      nil ->
        socket
        |> update_form(%{"topic_id" => topic_id})
        |> assign(:live_action, :add_tagging)

      tagging ->
        socket
        |> update_form(tagging)
        |> assign(:live_action, :edit_tagging)
    end
  end

  defp update_form(socket, params \\ %{}) do
    form = MemberForm.with_params(socket.assigns.taggings.form, params)
    delegate_assign(socket, :data, form.data)
  end

  defp dimensions_from_params(params, true) do
    %{
      "interest" => String.to_integer(params["interest"]),
      "experience" => String.to_integer(params["experience"])
    }
  end

  defp dimensions_from_params(_params, false), do: %{}
end
