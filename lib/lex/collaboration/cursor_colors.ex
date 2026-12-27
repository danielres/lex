defmodule Lex.Collaboration.CursorColors do
  @moduledoc "Allocates ephemeral cursor hues to live document channels."
  use GenServer

  def start_link(opts),
    do: GenServer.start_link(__MODULE__, %{}, name: Keyword.get(opts, :name, __MODULE__))

  def acquire(room, server \\ __MODULE__), do: GenServer.call(server, {:acquire, room})

  @impl true
  def init(rooms), do: {:ok, rooms}

  @impl true
  def handle_call({:acquire, room}, {pid, _}, rooms) do
    sessions = Map.get(rooms, room, %{})
    hue = sessions |> Map.values() |> next_hue()
    Process.monitor(pid, tag: {:cursor, room})
    {:reply, hue, Map.put(rooms, room, Map.put(sessions, pid, hue))}
  end

  @impl true
  def handle_info({{:cursor, room}, _, :process, pid, _}, rooms) do
    sessions = Map.delete(Map.get(rooms, room, %{}), pid)

    {:noreply,
     if(sessions == %{}, do: Map.delete(rooms, room), else: Map.put(rooms, room, sessions))}
  end

  defp next_hue([]), do: :rand.uniform(360) - 1

  defp next_hue(hues) do
    [first | rest] = Enum.sort(hues)

    {left, right} =
      Enum.zip([first | rest], rest ++ [first + 360])
      |> Enum.max_by(fn {a, b} -> b - a end)

    rem(div(left + right, 2), 360)
  end
end
