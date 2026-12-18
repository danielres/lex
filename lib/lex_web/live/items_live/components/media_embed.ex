defmodule LexWeb.ItemsLive.Components.MediaEmbed do
  use LexWeb, :html

  alias Lex.Items.DataFetcher

  attr :url, :any, required: true

  def render(assigns) do
    assigns = assign(assigns, :embed, DataFetcher.embed(assigns.url))

    ~H"""
    <.embed :if={@embed} embed={@embed} />
    """
  end

  defp embed(%{embed: %{provider: :google_maps}} = assigns) do
    ~H"""
    <div class="space-y-2">
      <iframe
        :if={@embed.src}
        allowfullscreen
        class="aspect-video min-h-[200px] w-full rounded"
        loading="lazy"
        referrerpolicy="strict-origin-when-cross-origin"
        src={@embed.src}
        title="Google Maps"
      ></iframe>
      <a class="btn btn-sm" href={@embed.directions} target="_blank" rel="noopener">
        <.icon name="hero-arrow-turn-down-right-micro" /> Directions
      </a>
    </div>
    """
  end

  defp embed(%{embed: %{provider: :youtube}} = assigns) do
    ~H"""
    <iframe
      allow="encrypted-media; picture-in-picture"
      allowfullscreen
      class="aspect-video w-full rounded"
      loading="lazy"
      referrerpolicy="strict-origin-when-cross-origin"
      src={@embed.src}
      title="YouTube video"
    ></iframe>
    """
  end
end
