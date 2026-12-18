defmodule Lex.Items.DataFetcher.GoogleMaps.Nominatim do
  use GenServer

  alias Lex.Items.DataFetcher.GoogleMaps.Nominatim

  @endpoint "https://nominatim.openstreetmap.org/search"
  @cache_size 256
  @interval 1_000

  def attribution do
    %{label: "© OpenStreetMap contributors", url: "https://www.openstreetmap.org/copyright"}
  end

  def start_link(opts) do
    GenServer.start_link(Nominatim, opts, name: Keyword.get(opts, :name, Nominatim))
  end

  def address(name, coordinates, server \\ Nominatim) do
    GenServer.call(server, {name, coordinates})
  catch
    :exit, _reason -> nil
  end

  @impl true
  def init(opts) do
    {:ok, %{cache: %{}, last_request: nil, http_get: Keyword.get(opts, :http_get, &Req.get/2)}}
  end

  @impl true
  def handle_call({name, coordinates} = key, _from, state) do
    now = System.monotonic_time(:millisecond)

    cond do
      Map.has_key?(state.cache, key) ->
        {:reply, state.cache[key], state}

      state.last_request && now - state.last_request < @interval ->
        {:reply, nil, state}

      true ->
        result = search(name, coordinates, state.http_get)
        state = %{state | last_request: System.monotonic_time(:millisecond)}

        case result do
          {:ok, address} ->
            cache = if map_size(state.cache) >= @cache_size, do: %{}, else: state.cache
            {:reply, address, %{state | cache: Map.put(cache, key, address)}}

          :error ->
            {:reply, nil, state}
        end
    end
  end

  defp search(name, coordinates, http_get) do
    endpoint = System.get_env("NOMINATIM_SEARCH_URL", @endpoint)

    with {:ok, bounds} <- viewbox(coordinates),
         {:ok, %Req.Response{status: 200, body: results}} when is_list(results) <-
           http_get.(endpoint,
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
           ) do
      {:ok, matching_address(results, name)}
    else
      _other -> :error
    end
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
      _other -> :error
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
