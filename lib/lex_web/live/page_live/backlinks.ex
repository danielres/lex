defmodule LexWeb.PageLive.Backlinks do
  use LexWeb, :html

  alias Lex.Wiki.Page
  alias LexWeb.PageReference

  def reset(socket), do: assign(socket, :backlinks, %{pages: [], more?: false})

  def load(socket), do: socket |> reset() |> fetch(nil)

  def load_more(%{assigns: %{backlinks: %{pages: pages, more?: true}}} = socket) do
    fetch(socket, List.last(pages).id)
  end

  def load_more(socket), do: socket

  defp fetch(%{assigns: %{page: %Page{id: page_id}}} = socket, after_id) do
    case Page.backlinks(socket.assigns.scope, page_id, after_id) do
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
    links =
      assigns.backlinks.pages
      |> Enum.map(&PageReference.from_page(assigns.scope, &1))
      |> Enum.reject(&is_nil/1)

    assigns = assign(assigns, :links, links)

    ~H"""
    <section :if={@links != []} class="mt-4 space-y-2" data-testid="page-backlinks">
      <h3 class="small-caps">Backlinks</h3>
      <ul class="space-y-1 text-sm">
        <li :for={link <- @links}>
          <.link patch={link.path} class="clickable">{link.title}</.link>
          <span class="ml-1 text-xs text-base-content/60">{kind_label(link.kind)}</span>
        </li>
      </ul>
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

  defp kind_label("wiki"), do: "Wiki"
  defp kind_label("topic"), do: "Topic"
  defp kind_label("member"), do: "Member"
end
