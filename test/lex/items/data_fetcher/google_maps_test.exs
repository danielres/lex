defmodule Lex.Items.DataFetcher.GoogleMapsTest do
  use ExUnit.Case, async: true

  alias Lex.Items.DataFetcher
  alias Lex.Items.DataFetcher.GoogleMaps
  alias Lex.Items.Schema

  test "the embed and directions use the selected pin, not the viewport center" do
    url = "https://www.google.com/maps/place/Caf%C3%A9+Berlin/@52.1,13.2,15z/data=!3d52.5!4d13.4"
    assert {:ok, %{values: %{"title" => "Café Berlin"}, attributions: %{}}} = DataFetcher.run(url)

    embed = GoogleMaps.embed(URI.parse(url), "test-key")
    assert query(embed.src)["q"] == "52.5,13.4"
    assert query(embed.directions)["destination"] == "52.5,13.4"
    refute String.contains?(embed.directions, "test-key")
  end

  test "a search link preserves the place ID and extracts an address" do
    url =
      "https://www.google.de/maps/search/?api=1&query=Hauptstra%C3%9Fe+12%2C+Berlin&query_place_id=ChIJ123"

    assert {:ok, %{values: %{"address" => "Hauptstraße 12, Berlin"}, attributions: %{}}} =
             DataFetcher.run(url)

    embed = GoogleMaps.embed(URI.parse(url), "test-key")
    assert query(embed.src)["q"] == "place_id:ChIJ123"
    assert query(embed.directions)["destination_place_id"] == "ChIJ123"
  end

  test "mixed-case hosts work throughout detection, resolution and embedding" do
    url = "https://WWW.Google.COM/maps/place/Berlin"
    assert DataFetcher.provider(url) == "google_maps"
    assert DataFetcher.provider("https://Maps.App.Goo.Gl/AbC") == "google_maps"
    assert {:ok, %{values: %{"title" => "Berlin"}}} = DataFetcher.run(url)
    assert %{provider: :google_maps, directions: directions} = DataFetcher.embed(url)
    assert query(directions)["destination"] == "Berlin"
  end

  test "shared links expand once and the saved item retains both URLs" do
    short = "https://maps.app.goo.gl/abc123?g_st=ic"
    full = "https://maps.google.com/?q=48.8584,2.2945"

    http_get = fn url, opts ->
      assert url == "https://maps.app.goo.gl/abc123"
      assert opts[:redirect] == false

      {:ok,
       Req.Response.new(
         status: 302,
         headers: [{"location", "https://Maps.Google.COM/?q=48.8584,2.2945"}]
       )}
    end

    assert {:ok, %{values: %{"resolved_url" => ^full} = outputs, attributions: %{}}} =
             GoogleMaps.resolve(URI.parse(short), http_get: http_get)

    type = Schema.Presets.fetch("place")
    draft = %{"title" => "Home", "fields" => Map.put(outputs, "url", short)}
    {item, errors} = Schema.validate_item(type, draft)
    assert errors == %{}
    assert item["fields"]["url"] == short
    assert Schema.embed_url(type, item, "url") == full
    assert %{provider: :google_maps} = DataFetcher.embed(full)
  end

  test "unrecognized redirects and viewport-only maps do not produce a destination" do
    http_get = fn _, _ ->
      {:ok,
       Req.Response.new(status: 302, headers: [{"location", "https://example.org/?q=Berlin"}])}
    end

    assert {:error, _} =
             GoogleMaps.resolve(URI.parse("https://goo.gl/maps/abc"), http_get: http_get)

    refute DataFetcher.embed("https://www.google.com/maps/@52.1,13.2,15z")
  end

  test "only named place listings need a supplementary address lookup" do
    url =
      "https://www.google.com/maps/place/Lidl/data=!1s0x47:0x8f!8m2!3d52.50614!4d13.41252!16s%2Fg%2F1tf5_9w8"

    uri = URI.parse(url)
    lookup = fn "Lidl", "52.50614,13.41252" -> "Heinrich-Heine-Straße 70" end

    assert {:ok, result} =
             GoogleMaps.resolve(uri, address_lookup: lookup)

    assert result.values["address"] == "Heinrich-Heine-Straße 70"
    assert result.attributions["address"].url == "https://www.openstreetmap.org/copyright"
    assert result.attributions["address"].label =~ "OpenStreetMap"

    skip = fn _, _ -> flunk("unexpected lookup") end

    assert {:ok, %{values: %{"title" => "Lidl"}, attributions: %{}}} =
             GoogleMaps.resolve(uri, address_lookup: skip, lookup_address?: false)

    for path <- [
          "/maps?q=52.50614,13.41252",
          "/maps/search/Home/data=!3d52.5!4d13.4",
          "/maps/place/Home/data=!3d52.5!4d13.4"
        ] do
      assert {:ok, _fields} =
               GoogleMaps.resolve(URI.parse("https://www.google.com" <> path),
                 address_lookup: skip
               )
    end
  end

  defp query(url), do: url |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()
end
