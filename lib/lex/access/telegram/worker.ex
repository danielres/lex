defmodule Lex.Access.Telegram.Worker do
  use GenServer
  alias Lex.Access.SourceGrants
  alias Lex.Access.Telegram.Sync
  alias Lex.ProviderConfig

  def child_spec(mode), do: %{id: {__MODULE__, mode}, start: {__MODULE__, :start_link, [mode]}}

  def start_link(mode) do
    enabled? = Application.get_env(:lex, :telegram_sync, true)
    configured? = mode == :expire or ProviderConfig.telegram_auth_enabled?()

    if enabled? and configured? do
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
    delay = run(mode)
    Process.send_after(self(), :tick, delay)
    {:noreply, mode}
  end

  defp run(:verify) do
    # TODO: Coordinate polling before running multiple nodes. See scaling.md.
    case Sync.run_due() do
      :more -> 0
      :ok -> 5_000
    end
  end

  defp run(:expire) do
    SourceGrants.expire()
    30_000
  end
end
