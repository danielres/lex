defmodule LexWeb.ItemsLive.Items.Components.MediaEmbed do
  use LexWeb, :html

  alias Lex.Items.DataFetcher

  attr :url, :any, required: true

  def render(assigns) do
    assigns = assigns |> assign(src: DataFetcher.embed_url(assigns.url))

    ~H"""
    <iframe
      :if={@src}
      allow="encrypted-media; picture-in-picture"
      allowfullscreen
      class="aspect-video w-full rounded"
      loading="lazy"
      referrerpolicy="strict-origin-when-cross-origin"
      src={@src}
      title="YouTube video"
    ></iframe>
    """
  end
end
