defmodule Lex.Library.AutoMedia do
  def run(url) do
    provider = detect_provider(URI.parse(url))
    {:ok, %{provider: provider, values: mock_values(provider)}}
  end

  def fields(provider) do
    for {key, label} <- provider_fields(provider) do
      %{"key" => key, "label" => label, "type" => "text"}
    end
  end

  def field_key(key), do: "auto_media.#{key}"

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

  defp provider_fields("youtube"), do: [{"channel", "Channel"}, {"duration", "Duration"}]
  defp provider_fields("spotify"), do: [{"artist", "Artist"}]
  defp provider_fields("google_maps"), do: [{"address", "Address"}]
  defp provider_fields(_provider), do: []

  defp mock_values("youtube"), do: %{"title" => "Sample YouTube video", "duration" => "12:34"}

  defp mock_values("spotify"),
    do: %{"title" => "Sample Spotify track", "artist" => "Example Artist"}

  defp mock_values("google_maps"),
    do: %{"title" => "Sample Google Maps place", "address" => "10 Example Street"}

  defp mock_values(_provider), do: %{}
end
