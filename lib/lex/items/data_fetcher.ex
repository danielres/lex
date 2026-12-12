defmodule Lex.Items.DataFetcher do
  alias Lex.Items.YouTube

  @output_types %{
    "title" => "text",
    "description" => "multiline_text",
    "channel" => "text",
    "duration" => "text",
    "thumbnail" => "image",
    "address" => "multiline_text",
    "artist" => "text"
  }

  def output_types, do: @output_types

  def run(url) do
    uri = URI.parse(url)

    case detect_provider(uri) do
      "youtube" -> YouTube.resolve(uri)
      provider -> {:ok, mock_values(provider)}
    end
  end

  defdelegate embed_url(url), to: YouTube

  def provider(url), do: detect_provider(URI.parse(url))

  defp detect_provider(%URI{host: host, path: path}) when is_binary(host) do
    case String.downcase(host) do
      host when host in ~w(youtube.com www.youtube.com m.youtube.com youtu.be) ->
        "youtube"

      host when host in ~w(open.spotify.com spotify.link) ->
        "spotify"

      host when host in ~w(maps.google.com maps.app.goo.gl) ->
        "google_maps"

      host when host in ~w(google.com www.google.com goo.gl) ->
        if path == "/maps" or String.starts_with?(path || "", "/maps/"), do: "google_maps"

      _other ->
        nil
    end
  end

  defp detect_provider(_uri), do: nil

  defp mock_values("spotify"),
    do: %{"title" => "Sample Spotify track", "artist" => "Example Artist"}

  defp mock_values("google_maps"),
    do: %{"title" => "Sample Google Maps place", "address" => "10 Example Street"}

  defp mock_values(_provider), do: %{}
end
