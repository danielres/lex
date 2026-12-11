defmodule Lex.Library.Automations do
  @adjectives ~w(fast quiet curious)
  @colors ~w(blue green red)
  @animals ~w(fish fox owl)

  def run("current_datetime", _url), do: {:ok, %{"timestamp" => DateTime.utc_now()}}

  def run("random_string", _url) do
    phrase = [Enum.random(@adjectives), Enum.random(@colors), Enum.random(@animals)]
    {:ok, %{"value" => Enum.join(phrase, " ")}}
  end

  def run("data_fetcher", url), do: Lex.Library.DataFetcher.run(url)

  def run(_action, _url), do: :error
end
