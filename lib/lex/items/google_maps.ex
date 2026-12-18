defmodule Lex.Items.GoogleMaps do
  @maps "https://www.google.com/maps"
  @short_links %{"maps.app.goo.gl" => "/", "goo.gl" => "/maps/"}
  @coordinates ~r/\A(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)\z/

  def matches?(%URI{host: host, path: path}) do
    case host do
      "maps.app.goo.gl" ->
        true

      "goo.gl" ->
        String.starts_with?(path || "", "/maps/")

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
      fields = %{"title" => place.title, "address" => place.address}

      fields =
        if expanded == uri,
          do: fields,
          else: Map.put(fields, "resolved_url", URI.to_string(expanded))

      {:ok, Map.reject(fields, fn {_key, value} -> is_nil(value) end)}
    else
      _other -> {:error, :invalid_maps_url}
    end
  end

  # Request only a share token on a known Google host. Never fetch the redirect target.
  defp expand(%URI{host: host, path: path} = uri, opts) when is_map_key(@short_links, host) do
    prefix = Map.fetch!(@short_links, host)
    http_get = Keyword.get(opts, :http_get, &Req.get/2)

    with true <- String.starts_with?(path || "", prefix),
         token = String.replace_prefix(path, prefix, ""),
         true <- Regex.match?(~r/\A[a-zA-Z0-9_-]{1,128}\z/, token),
         url = "https://" <> uri.host <> prefix <> token,
         {:ok, %Req.Response{status: status} = response} when status in 300..399 <-
           http_get.(url, redirect: false, retry: false, receive_timeout: 5_000),
         [location] <- Req.Response.get_header(response, "location") do
      URI.new(location)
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
    if matches?(uri) and not Map.has_key?(@short_links, uri.host) do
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
