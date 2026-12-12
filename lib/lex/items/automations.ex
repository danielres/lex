defmodule Lex.Items.Automations do
  alias Lex.Items.DataFetcher

  @adjectives ~w(fast quiet curious)
  @colors ~w(blue green red)
  @animals ~w(fish fox owl)

  def output_types("current_datetime"), do: %{"timestamp" => "text"}
  def output_types("random_string"), do: %{"value" => "text"}
  def output_types("data_fetcher"), do: DataFetcher.output_types()

  def run("current_datetime", _url), do: {:ok, %{"timestamp" => DateTime.utc_now()}}

  def run("random_string", _url) do
    phrase = [Enum.random(@adjectives), Enum.random(@colors), Enum.random(@animals)]
    {:ok, %{"value" => Enum.join(phrase, " ")}}
  end

  def run("data_fetcher", url), do: DataFetcher.run(url)

  def run(_action, _url), do: :error
end
