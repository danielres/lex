defmodule LexWeb.ItemsLive.Components.MediaEmbed do
  use LexWeb, :html

  alias Lex.Items.DataFetcher

  attr :url, :any, required: true

  def render(assigns) do
    assigns = assigns |> assign(embed: DataFetcher.embed(assigns.url))

    ~H"""
    <.embed :if={@embed} embed={@embed} url={@url} />
    """
  end

  defp embed(%{embed: %{provider: :google_maps}} = assigns) do
    ~H"""
    <div class="space-y-1">
      <iframe
        :if={@embed.src}
        allowfullscreen
        class="aspect-video min-h-[200px] w-full rounded"
        loading="lazy"
        referrerpolicy="strict-origin-when-cross-origin"
        src={@embed.src}
        title="Google Maps"
      ></iframe>

      <div class="flex gap-4 justify-end items-center">
        <a class="text-sm clickable" href={@url} target="_blank" rel="noopener">
          Open <.icon name="hero-arrow-up-right-mini" />
        </a>
        <span class="border-r border-base-content/40 h-4">&nbsp;</span>
        <a class="text-sm clickable" href={@embed.directions} target="_blank" rel="noopener">
          Directions <.icon name="hero-arrow-up-right-mini" />
        </a>
      </div>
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
