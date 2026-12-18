defmodule Lex.Items.DataFetcher do
  alias Lex.Items.DataFetcher.GoogleMaps
  alias Lex.Items.DataFetcher.YouTube

  @output_types %{
    "title" => "text",
    "description" => "multiline_text",
    "channel" => "text",
    "duration" => "text",
    "thumbnail" => "image",
    "resolved_url" => "url",
    "address" => "multiline_text",
    "artist" => "text"
  }

  def output_types, do: @output_types

  def dependent_outputs, do: ~w(address resolved_url)

  def run(url, outputs \\ Map.keys(@output_types)) do
    uri = parse_url(url)

    case detect_provider(uri) do
      "youtube" -> YouTube.resolve(uri)
      "google_maps" -> GoogleMaps.resolve(uri, lookup_address?: "address" in outputs)
      provider -> {:ok, %{values: mock_values(provider), attributions: %{}}}
    end
  end

  def embed(url) when is_binary(url) do
    uri = parse_url(url)

    case detect_provider(uri) do
      "google_maps" ->
        GoogleMaps.embed(uri)

      "youtube" ->
        if src = YouTube.embed_url(url), do: %{provider: :youtube, src: src}

      _other ->
        nil
    end
  end

  def embed(_url), do: nil

  def provider(url), do: detect_provider(parse_url(url))

  defp parse_url(url), do: url |> URI.parse() |> normalize_host()

  def normalize_host(%URI{host: host} = uri) when is_binary(host),
    do: %{uri | host: String.downcase(host)}

  def normalize_host(uri), do: uri

  defp detect_provider(%URI{host: host} = uri) when is_binary(host) do
    case host do
      host when host in ~w(youtube.com www.youtube.com m.youtube.com youtu.be) ->
        "youtube"

      host when host in ~w(open.spotify.com spotify.link) ->
        "spotify"

      _other ->
        if GoogleMaps.matches?(uri), do: "google_maps"
    end
  end

  defp detect_provider(_uri), do: nil

  defp mock_values("spotify"),
    do: %{"title" => "Sample Spotify track", "artist" => "Example Artist"}

  defp mock_values(_provider), do: %{}
end
