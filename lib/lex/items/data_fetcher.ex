defmodule Lex.Items.DataFetcher do
  alias Lex.Items.YouTube

  def run(url) do
    uri = URI.parse(url)
    provider = detect_provider(uri)

    case provider do
      "youtube" -> youtube_preview(uri)
      _other -> {:ok, %{provider: provider, values: mock_values(provider)}}
    end
  end

  defdelegate embed_url(url), to: YouTube

  def provider(url), do: detect_provider(URI.parse(url))

  def youtube_url?(url), do: detect_provider(URI.parse(url)) == "youtube"

  defp youtube_preview(uri) do
    case YouTube.resolve(uri) do
      {:ok, values} -> {:ok, %{provider: "youtube", values: values}}
      {:error, reason} -> {:ok, %{provider: "youtube", values: %{}, error: reason}}
    end
  end

  def fields("youtube") do
    [
      %{"key" => "channel", "type" => "text"},
      %{"key" => "duration", "type" => "text"},
      %{"key" => "thumbnail", "type" => "image"}
    ]
  end

  def fields("google_maps") do
    [%{"key" => "address", "type" => "multiline_text"}]
  end

  def fields(provider) do
    for key <- provider_fields(provider) do
      %{"key" => key, "type" => "text"}
    end
  end

  def field_key(key), do: "data_fetcher.#{key}"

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

  defp provider_fields("spotify"), do: ~w(artist)
  defp provider_fields(_provider), do: []

  defp mock_values("spotify"),
    do: %{"title" => "Sample Spotify track", "artist" => "Example Artist"}

  defp mock_values("google_maps"),
    do: %{"title" => "Sample Google Maps place", "address" => "10 Example Street"}

  defp mock_values(_provider), do: %{}
end
