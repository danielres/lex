defmodule Lex.Items.DataFetcher.GoogleMaps do
  alias Lex.Items.DataFetcher
  alias Lex.Items.DataFetcher.GoogleMaps.AddressResolver

  @maps "https://www.google.com/maps"
  @short_links %{"maps.app.goo.gl" => "/", "goo.gl" => "/maps/"}
  @coordinates ~r/\A(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)\z/

  def matches?(%URI{scheme: scheme} = uri) when scheme in ~w(http https) do
    not is_nil(short_url(uri)) or not is_nil(parse(uri))
  end

  def matches?(_uri), do: false

  defp maps_url?(%URI{host: host, path: path}) do
    case host do
      host when host in ~w(maps.google.com maps.google.de) ->
        true

      host when host in ~w(google.com www.google.com google.de www.google.de) ->
        path == "/maps" or String.starts_with?(path || "", "/maps/")

      _other ->
        false
    end
  end

  def resolve(uri, opts \\ []) do
    with {:ok, expanded} <- expand(uri, opts),
         %{destination: _} = place <- parse(expanded) do
      {address, attributions} = resolve_address(place, expanded, opts)

      values = %{
        "title" => place.title,
        "address" => address,
        "resolved_url" => if(expanded != uri, do: URI.to_string(expanded))
      }

      values = Map.reject(values, fn {_key, value} -> is_nil(value) end)
      {:ok, %{values: values, attributions: attributions}}
    else
      _other -> {:error, :invalid_maps_url}
    end
  end

  defp resolve_address(%{address: address}, _uri, _opts) when is_binary(address),
    do: {address, %{}}

  defp resolve_address(place, uri, opts) do
    lookup = Keyword.get(opts, :address_lookup, &AddressResolver.resolve/2)

    with true <- Keyword.get(opts, :lookup_address?, true),
         true <- named_listing?(uri, place.title),
         address when is_binary(address) <- lookup.(place.title, place.destination) do
      {address, %{"address" => AddressResolver.attribution()}}
    else
      _other -> {nil, %{}}
    end
  end

  # Only look up named Google listings, never a search query or a dropped pin.
  defp named_listing?(%URI{path: "/maps/place/" <> _ = path}, title) when is_binary(title) do
    byte_size(title) <= 256 and not String.contains?(title, "@") and
      path_label(path) == title and not is_nil(pin(path)) and
      Regex.match?(~r/!1s0x[0-9a-f]+:0x[0-9a-f]+!/i, path) and
      Regex.match?(~r/!16s%2F[gm]%2F/i, path)
  end

  defp named_listing?(_uri, _title), do: false

  # Request only a share token on a known Google host. Never fetch the redirect target.
  defp short_url(%URI{host: host, path: path}) do
    with prefix when is_binary(prefix) <- @short_links[host],
         true <- String.starts_with?(path || "", prefix),
         token = String.replace_prefix(path, prefix, ""),
         true <- Regex.match?(~r/\A[a-zA-Z0-9_-]{1,128}\z/, token) do
      "https://" <> host <> prefix <> token
    else
      _other -> nil
    end
  end

  defp expand(%URI{host: host} = uri, opts) when is_map_key(@short_links, host) do
    http_get = Keyword.get(opts, :http_get, &Req.get/2)

    with url when is_binary(url) <- short_url(uri),
         {:ok, %Req.Response{status: status} = response} when status in 300..399 <-
           http_get.(url, redirect: false, retry: false, receive_timeout: 5_000),
         [location] <- Req.Response.get_header(response, "location"),
         {:ok, expanded} <- URI.new(location) do
      {:ok, DataFetcher.normalize_host(expanded)}
    else
      _other -> :error
    end
  end

  defp expand(uri, _opts), do: {:ok, uri}

  def embed(uri, key \\ System.get_env("GOOGLE_MAPS_API_KEY")) do
    if place = parse(uri) do
      query = if place.id, do: "place_id:" <> place.id, else: place.destination
      params = %{"api" => "1", "destination" => place.destination}
      params = if place.id, do: Map.put(params, "destination_place_id", place.id), else: params

      src =
        if key not in [nil, ""] do
          @maps <> "/embed/v1/place?" <> URI.encode_query(key: key, q: query)
        end

      %{
        provider: :google_maps,
        src: src,
        directions: @maps <> "/dir/?" <> URI.encode_query(params)
      }
    end
  end

  defp parse(%URI{scheme: scheme} = uri) when scheme in ~w(http https) do
    if maps_url?(uri) do
      params = URI.decode_query(uri.query || "")
      path = uri.path || ""
      label = path_label(path) || params["query"] || params["q"]
      destination = pin(path) || label

      if valid_text?(destination) do
        title = if valid_text?(label) and not Regex.match?(@coordinates, label), do: label
        id = params["query_place_id"]

        %{
          destination: destination,
          id: if(valid_text?(id), do: id),
          title: title,
          address: address(title)
        }
      end
    end
  end

  defp parse(_uri), do: nil

  defp valid_text?(value) do
    is_binary(value) and String.valid?(value) and String.trim(value) != "" and
      not String.contains?(value, <<0>>)
  end

  defp address(nil), do: nil

  defp address(label) do
    case String.split(label, ", ", parts: 2) do
      [name, address] ->
        cond do
          String.match?(name, ~r/\d/) -> label
          String.match?(address, ~r/\d/) -> address
          true -> nil
        end

      [name] ->
        if String.match?(name, ~r/^\d+\s+|(?:street|road|straße|strasse|weg|platz)\s+\d/iu),
          do: name
    end
  end

  defp path_label(path) do
    case String.split(path, "/", trim: true) do
      ["maps", kind, value | _] when kind in ["place", "search"] ->
        unless String.starts_with?(value, ["@", "data="]), do: URI.decode_www_form(value)

      _ ->
        nil
    end
  end

  # @lat,lng is the viewport center. The selected pin can be elsewhere.
  defp pin(path) do
    case Regex.run(~r/!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)/, path) do
      [_, lat, lng] -> lat <> "," <> lng
      _ -> nil
    end
  end
end
