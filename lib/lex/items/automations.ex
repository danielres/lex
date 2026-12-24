defmodule Lex.Items.Automations do
  alias Lex.Items.DataFetcher

  @adjectives ~w(fast quiet curious)
  @colors ~w(blue green red)
  @animals ~w(fish fox owl)

  def output_types("current_datetime"), do: %{"timestamp" => "text"}
  def output_types("random_string"), do: %{"value" => "text"}
  def output_types("data_fetcher"), do: DataFetcher.output_types()

  def supports?("data_fetcher", url), do: DataFetcher.supports?(url)
  def supports?(action, _url), do: action in ~w(current_datetime random_string)

  def dependent_outputs("data_fetcher"), do: DataFetcher.dependent_outputs()
  def dependent_outputs(_action), do: []

  def run(action, url, mapping \\ %{})

  def run("current_datetime", _url, _mapping),
    do: {:ok, %{values: %{"timestamp" => DateTime.utc_now()}, attributions: %{}}}

  def run("random_string", _url, _mapping) do
    phrase = [Enum.random(@adjectives), Enum.random(@colors), Enum.random(@animals)]
    {:ok, %{values: %{"value" => Enum.join(phrase, " ")}, attributions: %{}}}
  end

  def run("data_fetcher", url, mapping),
    do: DataFetcher.run(url, Map.keys(mapping))

  def run(_action, _url, _mapping), do: :error
end
