defmodule Lex.Items.DataFetcherTest do
  use ExUnit.Case, async: true

  alias Lex.Items.DataFetcher

  test "provider detection requires a video, a destination or a share token" do
    assert DataFetcher.provider("https://WWW.YouTube.com/watch?v=eQxrcCr6UAc") == "youtube"
    assert DataFetcher.provider("https://youtu.be/eQxrcCr6UAc") == "youtube"

    for url <-
          ~w(https://youtube.com https://youtu.be/abc https://maps.google.com https://maps.app.goo.gl/ https://goo.gl/maps/ https://example.com/maps/place/Berlin) do
      refute DataFetcher.provider(url)
    end
  end
end
