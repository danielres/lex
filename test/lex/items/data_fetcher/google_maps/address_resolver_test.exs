defmodule Lex.Items.DataFetcher.GoogleMaps.AddressResolverTest do
  use ExUnit.Case, async: true

  alias Lex.Items.DataFetcher.GoogleMaps.AddressResolver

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

  test "each bounded lookup waits before requesting the address in the caller" do
    caller = self()

    wait = fn :nominatim, 1_000 ->
      send(caller, :ready)
      :ok
    end

    http_get = fn _url, opts ->
      assert self() == caller
      assert_received :ready
      send(caller, {:request, opts})
      {:ok, Req.Response.new(body: [@lidl])}
    end

    for _ <- 1..2 do
      address = AddressResolver.resolve("Lidl", @pin, http_get: http_get, wait: wait)
      assert address == "Heinrich-Heine-Straße 70\n10179 Berlin\nDeutschland"
    end

    assert_received {:request, opts}
    assert_received {:request, _opts}
    assert opts[:params][:bounded] == 1
    assert opts[:params][:q] == "Lidl"
    assert opts[:headers] == [{"user-agent", "Lex/1.0 (Place item lookup)"}]

    [west, north, east, south] =
      opts[:params][:viewbox] |> String.split(",") |> Enum.map(&String.to_float/1)

    assert west < 13.41252 and east > 13.41252
    assert north > 52.50614 and south < 52.50614
  end

  test "a timeout leaves the address blank without making a request" do
    wait = fn _, _ -> :timeout end
    http_get = fn _, _ -> flunk("unexpected request") end
    refute AddressResolver.resolve("Lidl", @pin, wait: wait, http_get: http_get)
  end

  test "a single exact name and complete street address are required" do
    for results <- [
          [],
          [@lidl, @lidl],
          [%{@lidl | "name" => "Other"}],
          [%{@lidl | "address" => %{}}]
        ] do
      http_get = fn _, _ -> {:ok, Req.Response.new(body: results)} end
      refute lookup(http_get)
    end
  end

  test "failed requests leave the address blank" do
    refute lookup(fn _, _ -> {:error, :timeout} end)
  end

  defp lookup(http_get) do
    AddressResolver.resolve("Lidl", @pin, http_get: http_get, wait: fn _, _ -> :ok end)
  end
end
