defmodule LexWeb.Live.PageRepository do
  use LexWeb, :live_view
  use LiveDelegate, path: [:page_repository]

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Collaboration
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageDocument
  alias LexWeb.Router.Path

  def on_mount(_params, _session, socket) do
    if connected?(socket) do
      Phoenix.PubSub.subscribe(Lex.PubSub, "topics:topics")
      Membership.subscribe_profiles(socket.assigns.scope)
    end

    socket |> delegate_assign(%{pages: []})
  end

  def reload(socket) do
    scope = socket.assigns.scope
    pages = Page.list_link_targets!(scope: scope)

    socket |> delegate_assign(:pages, pages)
  end

  def refresh(
        %{assigns: %{scope: %{space: %{id: space_id}}}} = socket,
        %Notification{resource: Topic, action: %{name: action}, data: %Topic{space_id: space_id}}
      )
      when action in [:create, :rename, :destroy] do
    socket |> reload()
  end

  def refresh(
        %{assigns: %{scope: %{space: %{id: space_id}}}} = socket,
        %Notification{
          resource: Membership,
          action: %{name: action},
          data: %Membership{space_id: space_id}
        }
      )
      when action in [:accept, :disable] do
    socket |> reload()
  end

  def refresh(
        %{assigns: %{scope: %{space: %{id: space_id}}}} = socket,
        %Notification{
          resource: Page,
          action: %{name: action},
          data: %Page{space_id: space_id, topic_id: nil, membership_id: nil}
        }
      )
      when action in [:create, :rename, :destroy] do
    socket |> reload()
  end

  def refresh(
        socket,
        %Notification{
          resource: PageDocument,
          action: %{name: :save},
          data: %{document_key: "main"} = document
        }
      ) do
    page_repository = socket.assigns.page_repository

    if page_repository |> includes_wiki_page?(document.page_id) do
      socket
      |> push_event(content_updated_event(), %{
        content_hash: document.content_hash,
        lexical_state: document.lexical_state,
        page_id: document.page_id
      })
    else
      socket
    end
  end

  def refresh(socket, _notification), do: socket

  def encode(page_repository, scope) do
    page_repository.pages
    |> Enum.map(fn page -> scope |> page_reference(page) end)
    |> Enum.reject(&is_nil/1)
    |> Jason.encode!()
  end

  defp includes_wiki_page?(page_repository, page_id) do
    Enum.any?(page_repository.pages, fn page ->
      match?(%Page{id: ^page_id, topic_id: nil, membership_id: nil}, page)
    end)
  end

  def ensure_event, do: delegate_event("ensure")
  def resolve_event, do: delegate_event("resolve")
  def load_content_event, do: delegate_event("load_content")
  def save_event, do: delegate_event("save")
  def content_updated_event, do: "page_content_updated"

  @impl true
  def handle_event("ensure", %{"title" => title}, socket) do
    scope = socket.assigns.scope

    scope
    |> Page.ensure(title)
    |> case do
      {:ok, page} ->
        reference = scope |> page_reference(page)

        {:reply, %{ok: true, page: reference}, socket}

      {:error, error} ->
        message = Exception.message(error)

        {:reply, %{ok: false, error: message}, socket}
    end
  end

  def handle_event("resolve", %{"id" => id}, socket) do
    scope = socket.assigns.scope

    with {:ok, %Page{} = page} <- Page.get_link_target(id, scope: scope, not_found_error?: false),
         %{} = reference <- scope |> page_reference(page) do
      {:reply, %{ok: true, page: reference}, socket}
    else
      _result -> {:reply, %{ok: false}, socket}
    end
  end

  def handle_event("load_content", %{"id" => id}, socket) do
    scope = socket.assigns.scope

    with {:ok, page} <- Page.get(id, scope: scope),
         {:ok, content} <- scope |> PageDocument.get_content(page, "main") do
      {:reply, %{ok: true, content: content}, socket}
    else
      {:error, _error} -> {:reply, %{ok: false}, socket}
    end
  end

  def handle_event(
        "save",
        %{"documents" => documents, "page_id" => page_id},
        socket
      )
      when is_list(documents) do
    scope = socket.assigns.scope

    with {:ok, page} <- Page.get(page_id, scope: scope),
         :ok <- scope |> Collaboration.save(page, documents) do
      {:reply, %{ok: true}, socket}
    else
      {:error, reason} -> {:reply, %{ok: false, error: inspect(reason)}, socket}
    end
  end

  def handle_event("save", _params, socket) do
    {:reply, %{ok: false, error: "invalid save"}, socket}
  end

  defp page_reference(scope, %Page{topic_id: nil, membership_id: nil} = page),
    do: page_reference(scope, page.id, "wiki", page, page.name)

  defp page_reference(scope, %Page{topic: %Topic{} = topic} = page),
    do: page_reference(scope, page.id, "topic", topic, topic.name)

  defp page_reference(scope, %Page{membership: %Membership{status: :active} = member} = page),
    do: page_reference(scope, page.id, "member", member, member.display_name)

  defp page_reference(_scope, %Page{}), do: nil

  defp page_reference(scope, id, kind, %{slug: slug} = target, title)
       when is_binary(slug) and is_binary(title),
       do: %{id: id, kind: kind, path: Path.to(scope, target), slug: slug, title: title}

  defp page_reference(_scope, _id, _kind, _target, _title), do: nil
end
