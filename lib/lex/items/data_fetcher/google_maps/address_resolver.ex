defmodule Lex.Items.DataFetcher.GoogleMaps.AddressResolver do
  alias Lex.RateLimiter

  @endpoint "https://nominatim.openstreetmap.org/search"
  @interval_ms 1_000

  def attribution do
    %{label: "© OpenStreetMap contributors", url: "https://www.openstreetmap.org/copyright"}
  end

  def resolve(name, coordinates, opts \\ []) do
    with {:ok, bounds} <- viewbox(coordinates),
         {:ok, %Req.Response{status: 200, body: results}} when is_list(results) <-
           search(name, bounds, opts) do
      matching_address(results, name)
    else
      _other -> nil
    end
  end

  defp search(name, bounds, opts) do
    endpoint = System.get_env("NOMINATIM_SEARCH_URL", @endpoint)
    http_get = Keyword.get(opts, :http_get, &Req.get/2)
    wait = Keyword.get(opts, :wait, &RateLimiter.wait/2)

    request = [
      params: [
        q: name,
        viewbox: bounds,
        bounded: 1,
        format: "jsonv2",
        addressdetails: 1,
        limit: 3
      ],
      headers: [{"user-agent", "Lex/1.0 (Place item lookup)"}],
      connect_options: [timeout: 1_500],
      receive_timeout: 2_000,
      redirect: false,
      retry: false
    ]

    with :ok <- wait.(:nominatim, @interval_ms), do: http_get.(endpoint, request)
  end

  # Roughly 150 metres on either side of the pin.
  defp viewbox(coordinates) do
    with [lat, lon] <- String.split(coordinates, ","),
         {lat, ""} when lat > -89 and lat < 89 <- Float.parse(lat),
         {lon, ""} when lon >= -180 and lon <= 180 <- Float.parse(lon) do
      dy = 0.00135
      dx = dy / :math.cos(lat * :math.pi() / 180)
      {:ok, Enum.join([lon - dx, lat + dy, lon + dx, lat - dy], ",")}
    else
      _other -> nil
    end
  end

  defp matching_address([%{"name" => match, "address" => address}], name)
       when is_binary(match) and is_map(address) do
    if String.downcase(match) == String.downcase(name), do: format_address(address)
  end

  defp matching_address(_results, _name), do: nil

  defp format_address(%{"road" => road, "house_number" => number} = address)
       when is_binary(road) and is_binary(number) do
    city = address["city"] || address["town"] || address["village"]

    if is_binary(city) do
      locality = Enum.filter([address["postcode"], city], &is_binary/1) |> Enum.join(" ")

      ["#{road} #{number}", locality, address["country"]]
      |> Enum.filter(&is_binary/1)
      |> Enum.join("\n")
    end
  end

  defp format_address(_address), do: nil
end
