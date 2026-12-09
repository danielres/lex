defmodule LexWeb.Live.Tagging.Sorting do
  import Phoenix.Component, only: [assign: 3]
  import Phoenix.LiveView, only: [get_connect_params: 1, push_event: 3]

  @default %{by: :interest, direction: :desc}
  @fields %{"alpha" => :alpha, "experience" => :experience, "interest" => :interest}
  @directions %{"asc" => :asc, "desc" => :desc}

  def load(socket, preference) do
    scope = socket.assigns.scope
    params = get_connect_params(socket) || %{}
    load(scope, Map.get(params, "local_settings", %{}), preference)
  end

  def load(scope, local_settings, preference) do
    with %{"by" => by, "direction" => direction} <-
           get_in(local_settings, settings_path(scope.user.id, preference)),
         {:ok, by} <- Map.fetch(@fields, by),
         {:ok, direction} <- Map.fetch(@directions, direction) do
      %{by: by, direction: direction}
    else
      _other -> @default
    end
  end

  def change(current, value) do
    with {:ok, by} <- Map.fetch(@fields, value) do
      direction =
        case current do
          %{by: ^by, direction: :asc} -> :desc
          %{by: ^by, direction: :desc} -> :asc
          _other -> if by == :alpha, do: :asc, else: :desc
        end

      {:ok, %{by: by, direction: direction}}
    end
  end

  def persist(socket, preference, sorting) do
    user_id = socket.assigns.scope.user.id
    by = Atom.to_string(sorting.by)
    direction = Atom.to_string(sorting.direction)
    path = Enum.map(settings_path(user_id, preference), &Access.key(&1, %{}))
    values = %{"by" => by, "direction" => direction}
    local_settings = put_in(socket.assigns.local_settings, path, values)

    socket
    |> assign(:local_settings, local_settings)
    |> push_event("local-settings-changed", %{
      users: %{user_id => %{preference => %{sorting: %{by: by, direction: direction}}}}
    })
  end

  defp settings_path(user_id, preference),
    do: ["users", user_id, Atom.to_string(preference), "sorting"]
end
