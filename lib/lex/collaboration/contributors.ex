defmodule Lex.Collaboration.Contributors do
  @moduledoc false

  use GenServer

  def start_link(options) do
    GenServer.start_link(__MODULE__, %{}, Keyword.put_new(options, :name, __MODULE__))
  end

  def record(room, membership_id) do
    GenServer.call(__MODULE__, {:record, room, membership_id})
  end

  def capture(rooms) do
    GenServer.call(__MODULE__, {:capture, Enum.uniq(rooms)})
  end

  def acknowledge(%{rooms: rooms, sequence: sequence}) do
    GenServer.call(__MODULE__, {:acknowledge, rooms, sequence})
  end

  @impl true
  def init(_state) do
    {:ok, %{rooms: %{}, sequence: 0}}
  end

  @impl true
  def handle_call({:record, room, membership_id}, _from, state) do
    sequence = state.sequence + 1

    rooms =
      Map.update(state.rooms, room, %{membership_id => sequence}, fn contributors ->
        Map.put(contributors, membership_id, sequence)
      end)

    {:reply, :ok, %{state | rooms: rooms, sequence: sequence}}
  end

  def handle_call({:capture, rooms}, _from, state) do
    contributor_membership_ids =
      rooms
      |> Enum.flat_map(fn room -> state.rooms |> Map.get(room, %{}) |> Map.keys() end)
      |> Enum.uniq()

    capture = %{
      contributor_membership_ids: contributor_membership_ids,
      rooms: rooms,
      sequence: state.sequence
    }

    {:reply, capture, state}
  end

  def handle_call({:acknowledge, rooms, sequence}, _from, state) do
    tracked_rooms =
      Enum.reduce(rooms, state.rooms, fn room, tracked_rooms ->
        contributors =
          tracked_rooms
          |> Map.get(room, %{})
          |> Map.reject(fn {_membership_id, contribution_sequence} ->
            contribution_sequence <= sequence
          end)

        if contributors == %{} do
          Map.delete(tracked_rooms, room)
        else
          Map.put(tracked_rooms, room, contributors)
        end
      end)

    {:reply, :ok, %{state | rooms: tracked_rooms}}
  end
end
