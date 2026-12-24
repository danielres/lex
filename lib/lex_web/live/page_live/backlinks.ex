defmodule LexWeb.PageLive.Backlinks do
  use LexWeb, :html

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageLink
  alias LexWeb.PageReference

  def reset(socket), do: assign(socket, :backlinks, %{pages: [], more?: false})

  def load(socket), do: socket |> reset() |> fetch(nil)

  def load_more(%{assigns: %{backlinks: %{more?: true}}} = socket) do
    pages = socket.assigns.backlinks.pages
    fetch(socket, List.last(pages).id)
  end

  def load_more(socket), do: socket

  def handle_notification(
        %{assigns: %{live_action: mode, page: %Page{}}} = socket,
        notification
      )
      when mode in [:info, :rename] do
    page_id = socket.assigns.page.id

    case notification do
      %Notification{
        resource: PageLink,
        action: %{name: action},
        data: %{target_page_id: ^page_id}
      }
      when action in [:create, :destroy] ->
        load(socket)

      %Notification{resource: resource, action: %{name: action}}
      when resource in [Page, Topic] and action in [:rename, :destroy] ->
        load(socket)

      %Notification{resource: Membership, action: %{name: action}}
      when action in [:accept, :disable] ->
        load(socket)

      _notification ->
        socket
    end
  end

  def handle_notification(socket, _notification), do: socket

  defp fetch(%{assigns: %{page: %Page{}}} = socket, after_id) do
    scope = socket.assigns.scope
    page_id = socket.assigns.page.id

    case Page.backlinks(scope, page_id, after_id) do
      {:ok, pages, more?} ->
        assign(socket, :backlinks, %{pages: socket.assigns.backlinks.pages ++ pages, more?: more?})

      {:error, _error} ->
        socket
    end
  end

  defp fetch(socket, _after_id), do: socket

  attr :backlinks, :map, required: true
  attr :scope, Lex.Scope, required: true

  def render(assigns) do
    links_by_kind =
      assigns.backlinks.pages
      |> Enum.map(&PageReference.from_page(assigns.scope, &1))
      |> Enum.reject(&is_nil/1)
      |> Enum.group_by(& &1.kind)

    groups =
      for {kind, heading} <- [{"wiki", "Wiki"}, {"topic", "Topics"}, {"member", "Members"}],
          links = Map.get(links_by_kind, kind, []),
          links != [] do
        {heading, Enum.sort_by(links, &String.downcase(&1.title))}
      end

    assigns = assigns |> assign(groups: groups)

    ~H"""
    <section :if={@groups != []} class="space-y-1" data-testid="page-backlinks">
      <h3 class="small-caps">Backlinks</h3>

      <div class="grid grid-cols-[max-content_minmax(0,1fr)] gap-x-4 gap-y-1">
        <section
          :for={{heading, links} <- @groups}
          class="col-span-2 grid grid-cols-subgrid text-sm ml-2"
        >
          <h4 class="opacity-70 font-semibold">{heading}</h4>
          <ul class="flex flex-wrap">
            <li :for={link <- links} class="[&:not(:last-child)>a]:after:content-[','] mr-1.5">
              <.link patch={link.path} class="clickable">{link.title}</.link>
            </li>
          </ul>
        </section>
      </div>

      <button
        :if={@backlinks.more?}
        class="btn btn-ghost btn-sm"
        phx-click="backlinks:more"
        type="button"
      >
        Load more
      </button>
    </section>
    """
  end
end
