defmodule Lex.Items.DataFetcher.GoogleMaps.NominatimTest do
  use ExUnit.Case, async: true

  alias Lex.Items.DataFetcher.GoogleMaps.Nominatim

  @pin "52.50614,13.41252"
  @lidl %{
    "name" => "Lidl",
    "address" => %{
      "road" => "Heinrich-Heine-Straße",
      "house_number" => "70",
      "postcode" => "10179",
      "city" => "Berlin",
      "country" => "Deutschland"
    }
  }

  test "a bounded lookup is cached and a second uncached query is rate limited" do
    caller = self()

    server =
      start_lookup(fn _url, opts ->
        send(caller, {:request, opts})
        {:ok, Req.Response.new(body: [@lidl])}
      end)

    address = Nominatim.address("Lidl", @pin, server)
    assert address == "Heinrich-Heine-Straße 70\n10179 Berlin\nDeutschland"
    assert_received {:request, opts}
    assert opts[:params][:bounded] == 1
    assert opts[:params][:q] == "Lidl"
    assert opts[:headers] == [{"user-agent", "Lex/1.0 (Place item lookup)"}]

    [west, north, east, south] =
      opts[:params][:viewbox] |> String.split(",") |> Enum.map(&String.to_float/1)

    assert west < 13.41252 and east > 13.41252
    assert north > 52.50614 and south < 52.50614
    assert Nominatim.address("Lidl", @pin, server) == address
    refute Nominatim.address("Other shop", @pin, server)
    refute_received {:request, _opts}
  end

  test "a single exact name and complete street address are required" do
    for results <- [
          [],
          [@lidl, @lidl],
          [%{@lidl | "name" => "Other"}],
          [%{@lidl | "address" => %{}}]
        ] do
      server = start_lookup(fn _, _ -> {:ok, Req.Response.new(body: results)} end)
      refute Nominatim.address("Lidl", @pin, server)
    end
  end

  test "failed requests leave the address blank" do
    server = start_lookup(fn _, _ -> {:error, :timeout} end)
    refute Nominatim.address("Lidl", @pin, server)
  end

  defp start_lookup(http_get) do
    start_supervised!({Nominatim, name: nil, http_get: http_get}, id: make_ref())
  end
end
