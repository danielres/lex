defmodule Lex.Library.Automations do
  def run("current_datetime"), do: {:ok, DateTime.utc_now() |> DateTime.to_iso8601()}
  def run(_action), do: :error
end
