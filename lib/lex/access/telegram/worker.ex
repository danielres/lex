defmodule Lex.Access.Telegram.Worker do
  use GenServer
  alias Lex.Access.Telegram.Sync

  def child_spec(mode), do: %{id: {__MODULE__, mode}, start: {__MODULE__, :start_link, [mode]}}

  def start_link(mode) do
    if System.get_env("TELEGRAM_BOT_TOKEN") not in [nil, ""] and
         Application.get_env(:lex, :telegram_sync, true) do
      GenServer.start_link(__MODULE__, mode)
    else
      :ignore
    end
  end

  @impl true
  def init(mode) do
    send(self(), :tick)
    {:ok, mode}
  end

  @impl true
  def handle_info(:tick, mode) do
    case mode do
      :verify -> Sync.run_due()
      :expire -> Sync.expire()
    end

    Process.send_after(self(), :tick, if(mode == :verify, do: 5_000, else: 30_000))
    {:noreply, mode}
  end
end
