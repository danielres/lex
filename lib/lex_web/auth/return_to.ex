defmodule LexWeb.Auth.ReturnTo do
  import Phoenix.Controller, only: [current_path: 1]
  import Plug.Conn

  alias LexWeb.Router.Path

  # The session lives in a cookie. Leave room for authentication data.
  @max_destination_bytes 1024

  def remember_destination(%{method: "GET", assigns: %{current_user: nil}} = conn, _) do
    destination = current_path(conn) |> local_destination()
    put_session(conn, :return_to, destination)
  end

  def remember_destination(conn, _), do: conn

  def take(conn) do
    destination = get_session(conn, :return_to) |> local_destination()
    {delete_session(conn, :return_to), destination}
  end

  defp local_destination("//" <> _), do: Path.spaces()

  defp local_destination("/" <> _ = path) when byte_size(path) <= @max_destination_bytes do
    # Browsers can drop control characters or interpret backslashes as slashes.
    if String.contains?(path, ["\\", "/%09"]) or Regex.match?(~r/[\x00-\x1F\x7F]/, path) do
      Path.spaces()
    else
      path
    end
  end

  defp local_destination(_), do: Path.spaces()
end
