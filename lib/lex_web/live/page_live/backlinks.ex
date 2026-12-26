defmodule LexWeb.PageLive.Backlinks do
  use LexWeb, :html
  use LiveDelegate, path: [:backlinks]

  require Logger

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageLink
  alias LexWeb.Layouts
  alias LexWeb.PageReference

  def load(socket) do
    page = socket.assigns.page
    available? = not is_nil(page) and Page.has_backlinks?(socket.assigns.scope, page.id)
    assign(socket, :backlinks, %{available?: available?, pages: [], more?: false})
  end

  def open?(backlinks), do: backlinks.pages != []

  def close(socket) do
    assign(socket, :backlinks, %{socket.assigns.backlinks | pages: [], more?: false})
  end

  def toggle(socket) do
    backlinks = socket.assigns.backlinks
    if open?(backlinks), do: close(socket), else: fetch(socket, nil)
  end

  def handle_event("more", _params, %{assigns: %{backlinks: %{more?: true}}} = socket) do
    pages = socket.assigns.backlinks.pages
    {:noreply, fetch(socket, List.last(pages).id)}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  def handle_info(
        %Notification{resource: PageLink, action: %{name: action}, data: %{target_page_id: id}},
        %{assigns: %{page: %Page{id: id}}} = socket
      )
      when action in [:create, :destroy] do
    {:noreply, refresh(socket)}
  end

  def handle_info(%Notification{resource: resource, action: %{name: :rename}}, socket)
      when resource in [Page, Topic] do
    socket = if open?(socket.assigns.backlinks), do: fetch(socket, nil), else: socket
    {:noreply, socket}
  end

  def handle_info(%Notification{resource: resource, action: %{name: action}}, socket)
      when resource in [Page, Topic] and action == :destroy
      when resource == Membership and action in [:accept, :disable] do
    {:noreply, refresh(socket)}
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  defp refresh(socket) do
    if open?(socket.assigns.backlinks), do: fetch(socket, nil), else: load(socket)
  end

  defp fetch(%{assigns: %{page: %Page{}}} = socket, after_id) do
    scope = socket.assigns.scope
    page_id = socket.assigns.page.id

    case Page.backlinks(scope, page_id, after_id) do
      {:ok, pages, more?} ->
        pages = if after_id, do: socket.assigns.backlinks.pages ++ pages, else: pages
        assign(socket, :backlinks, %{available?: pages != [], pages: pages, more?: more?})

      {:error, error} ->
        Logger.error(
          "Failed to load backlinks for page #{page_id}: #{Exception.format(:error, error)}"
        )

        socket
    end
  end

  defp fetch(socket, _after_id), do: socket

  attr :backlinks, :map, required: true

  def render_button(assigns) do
    ~H"""
    <Layouts.action_button
      active?={open?(@backlinks)}
      aria-expanded={to_string(open?(@backlinks))}
      data-testid="backlinks-toggle"
      disabled={!@backlinks.available?}
      icon="hero-link-mini"
      phx-click={delegate_event("toggle")}
      title="Backlinks"
    />
    """
  end

  attr :backlinks, :map, required: true
  attr :class, :string, default: ""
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
    <section
      :if={@groups != []}
      id="page-backlinks"
      class={["space-y-1", @class]}
      data-testid="page-backlinks"
    >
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
        phx-click={delegate_event("more")}
        type="button"
      >
        Load more
      </button>
    </section>
    """
  end
end
