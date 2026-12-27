defmodule Lex.Access.Telegram.Worker do
  use GenServer
  alias Lex.Access.Telegram.Sync

  def start_link(_opts) do
    if System.get_env("TELEGRAM_BOT_TOKEN") && Application.get_env(:lex, :telegram_sync, true) do
      GenServer.start_link(__MODULE__, nil)
    else
      :ignore
    end
  end

  @impl true
  def init(_) do
    send(self(), :expire)
    send(self(), :run)
    {:ok, nil}
  end

  @impl true
  def handle_info(:run, state) do
    Sync.run_due()
    Process.send_after(self(), :run, 5_000)
    {:noreply, state}
  end

  def handle_info(:expire, state) do
    Sync.expire()
    Process.send_after(self(), :expire, 30_000)
    {:noreply, state}
  end
end
