defmodule LexWeb.Router.LiveSpaceAccess do
  @moduledoc """
  Establishes and maintains space access for routed LiveViews.

  It resolves the current space and membership during mount, keeps the membership
  synchronized while connected, and routes the user when their access changes.

  Immediately blocks and redirects a member when their space access is revoked.
  """

  use LexWeb, :live_view

  alias Ash.Notifier.Notification
  alias Lex.Accounts.Membership
  alias Lex.Accounts.Space
  alias LexWeb.Router.Path

  def on_mount(:default, %{"space_slug" => slug}, _session, socket) do
    scope = socket.assigns.scope
    space = Space.get_by_slug!(slug, scope: scope)
    scope = %{scope | space: space}
    socket = socket |> assign(scope: scope)

    socket =
      if connected?(socket) do
        :ok = Lex.Access.Changes.subscribe(scope)
        :ok = scope |> Membership.subscribe()
        socket |> attach_hook(:space_access, :handle_info, &revalidate_space_access/2)
      else
        socket
      end

    {socket, destination} = refresh_membership(socket)

    case destination do
      nil -> {:cont, socket}
      path -> {:halt, socket |> redirect(to: path)}
    end
  end

  def on_mount(:default, _params, _session, socket), do: {:cont, socket}

  defp revalidate_space_access({Lex.Access.Changes, space_ids}, socket) do
    if socket.assigns.scope.space.id in space_ids, do: revalidate(socket), else: {:halt, socket}
  end

  defp revalidate_space_access(
         %Notification{resource: Membership, data: %{user_id: user_id, space_id: space_id}},
         %{assigns: %{scope: %{user: %{id: user_id}, space: %{id: space_id}}}} = socket
       ),
       do: revalidate(socket)

  defp revalidate_space_access(_message, socket), do: {:cont, socket}

  defp revalidate(socket) do
    {socket, destination} = refresh_membership(socket)

    socket =
      case destination do
        nil -> socket
        path -> socket |> push_navigate(to: path)
      end

    {:halt, socket}
  end

  defp refresh_membership(socket) do
    scope = socket.assigns.scope

    case Lex.Access.entry(scope) do
      {:ok, membership} ->
        scope = %{scope | membership: membership}
        destination = membership_destination(scope, membership, socket.assigns.live_action)
        {assign(socket, scope: scope), destination}

      _denied ->
        {socket, Path.spaces()}
    end
  end

  defp membership_destination(_scope, nil, :join), do: nil
  defp membership_destination(scope, nil, _action), do: Path.onboarding(scope)
  defp membership_destination(scope, %Membership{}, :join), do: Path.to(scope.space)
  defp membership_destination(_scope, %Membership{}, _action), do: nil
end
