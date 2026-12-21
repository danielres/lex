defmodule Lex.Items.DataFetcher.YouTube do
  @endpoint "https://www.googleapis.com/youtube/v3/videos"
  @thumbnail_sizes ~w(maxres standard high medium default)
  @video_id ~r/\A[A-Za-z0-9_-]{11}\z/

  def matches?(%URI{scheme: scheme} = uri) do
    scheme in ~w(http https) and match?({:ok, _}, video_id(uri))
  end

  def resolve(%URI{} = uri, opts \\ []) do
    api_key = Keyword.get_lazy(opts, :api_key, fn -> System.get_env("YOUTUBE_DATA_API_KEY") end)
    http_get = Keyword.get(opts, :http_get, &Req.get/2)

    with {:ok, id} <- video_id(uri),
         :ok <- check_api_key(api_key),
         {:ok, %Req.Response{status: 200, body: body}} <-
           http_get.(@endpoint,
             params: [
               part: "snippet,contentDetails",
               fields:
                 "items(snippet(title,description,channelTitle,thumbnails),contentDetails(duration))",
               id: id
             ],
             headers: [{"x-goog-api-key", api_key}],
             receive_timeout: 5_000,
             redirect: false,
             retry: false
           ) do
      metadata(body)
    else
      {:ok, %Req.Response{}} -> {:error, :request_failed}
      {:error, reason} when is_atom(reason) -> {:error, reason}
      {:error, _error} -> {:error, :request_failed}
    end
  end

  def embed_url(url) when is_binary(url) do
    with {:ok, %URI{scheme: scheme} = uri} when scheme in ~w(http https) <- URI.new(url),
         {:ok, id} <- video_id(uri) do
      "https://www.youtube-nocookie.com/embed/#{id}"
    else
      _other -> nil
    end
  end

  def embed_url(_url), do: nil

  defp video_id(%URI{host: host, path: path, query: query}) do
    id =
      case {String.downcase(host || ""), String.split(path || "", "/", trim: true)} do
        {"youtu.be", [id]} ->
          id

        {host, ["watch"]} when host in ~w(youtube.com www.youtube.com m.youtube.com) ->
          URI.decode_query(query || "")["v"]

        {host, [kind, id]}
        when host in ~w(youtube.com www.youtube.com m.youtube.com) and
               kind in ~w(shorts live embed) ->
          id

        _other ->
          nil
      end

    if is_binary(id) and Regex.match?(@video_id, id),
      do: {:ok, id},
      else: {:error, :invalid_video_url}
  end

  defp check_api_key(key) when is_binary(key) and key != "", do: :ok
  defp check_api_key(_key), do: {:error, :missing_api_key}

  defp metadata(%{"items" => [%{"snippet" => snippet} = item | _items]}) when is_map(snippet) do
    values = %{
      "title" => snippet["title"],
      "description" => snippet["description"],
      "channel" => snippet["channelTitle"],
      "thumbnail" => thumbnail_url(snippet["thumbnails"]),
      "duration" => format_duration(get_in(item, ["contentDetails", "duration"]))
    }

    values =
      Map.filter(values, fn {_field, value} -> is_binary(value) and String.trim(value) != "" end)

    {:ok, %{values: values, attributions: %{}}}
  end

  defp metadata(%{"items" => []}), do: {:error, :video_unavailable}
  defp metadata(_body), do: {:error, :invalid_response}

  defp thumbnail_url(thumbnails) when is_map(thumbnails) do
    Enum.find_value(@thumbnail_sizes, fn size ->
      with %{"url" => url} when is_binary(url) <- thumbnails[size],
           {:ok, %URI{scheme: "https", host: host}} when is_binary(host) and host != "" <-
             URI.new(url) do
        url
      else
        _other -> nil
      end
    end)
  end

  defp thumbnail_url(_thumbnails), do: nil

  defp format_duration(duration) when is_binary(duration) do
    case Regex.named_captures(
           ~r/\AP(?:(?<days>\d+)D)?(?:T(?:(?<hours>\d+)H)?(?:(?<minutes>\d+)M)?(?:(?<seconds>\d+)S)?)?\z/,
           duration
         ) do
      nil ->
        nil

      parts ->
        seconds =
          number(parts["days"]) * 86_400 + number(parts["hours"]) * 3_600 +
            number(parts["minutes"]) * 60 + number(parts["seconds"])

        minutes = div(seconds, 60)
        seconds = pad(rem(seconds, 60))

        if minutes >= 60,
          do: "#{div(minutes, 60)}:#{pad(rem(minutes, 60))}:#{seconds}",
          else: "#{minutes}:#{seconds}"
    end
  end

  defp format_duration(_duration), do: nil

  defp number(""), do: 0
  defp number(value), do: String.to_integer(value)

  defp pad(value), do: value |> Integer.to_string() |> String.pad_leading(2, "0")
end
