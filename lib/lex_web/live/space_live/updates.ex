defmodule LexWeb.SpaceLive.Updates do
  use LexWeb, :live_view
  use LiveDelegate, path: [:updates]

  alias Lex.Accounts.MemberProfile
  alias Lex.Accounts.Membership
  alias Lex.Updates
  alias LexWeb.Router.Path
  alias Utils.Time

  def on_mount(_params, _session, socket) do
    scope = socket.assigns.scope
    updates = scope |> Updates.recent()
    membership_ids = updates |> Enum.flat_map(& &1.credited_membership_ids) |> Enum.uniq()
    identities = scope |> MemberProfile.resolve_by_membership_ids(membership_ids)

    updates =
      Enum.map(updates, fn entry ->
        actors = Enum.flat_map(entry.credited_membership_ids, &List.wrap(identities[&1]))
        Map.put(entry, :actors, actors)
      end)

    socket |> delegate_assign(updates)
  end

  attr :updates, :list, required: true
  attr :scope, :map, required: true

  @impl true
  def render(assigns) do
    ~H"""
    <p :if={@updates == []} class="text-sm opacity-70">No recent updates</p>
    <ul :if={@updates != []} class="divide-y divide-base-content/10">
      <li :for={entry <- @updates} class="py-2">
        <.entry entry={entry} scope={@scope} />
      </li>
    </ul>
    """
  end

  attr :entry, :map, required: true
  attr :scope, :map, required: true

  defp entry(assigns) do
    entry = assigns.entry

    assigns =
      assigns
      |> assign(:path, target_path(assigns.scope, entry))
      |> assign(:label, target_label(entry.target))

    ~H"""
    <div class={[
      "flex flex-wrap items-baseline gap-x-3",
      "opacity-80 hover:opacity-100 transition"
    ]}>
      <div>
        <%= case @entry.kind do %>
          <% :joined -> %>
            <.actors identities={@entry.actors} scope={@scope} /> joined the space
          <% :renamed -> %>
            <.actors identities={@entry.actors} scope={@scope} /> renamed {@entry.before} to
            <.target path={@path} label={@entry.after} />
          <% kind -> %>
            <.actors identities={@entry.actors} scope={@scope} /> {verb(kind)}
            <.target path={@path} label={@label} />
        <% end %>
      </div>
      <time datetime={DateTime.to_iso8601(@entry.at)} class="text-xs opacity-70">
        {@entry.at |> Time.relative()}
      </time>
    </div>
    """
  end

  attr :identities, :list, required: true
  attr :scope, :map, required: true

  defp actors(assigns) do
    ~H"""
    <strong :if={@identities == []}>A member</strong>
    <strong :if={@identities != []}>
      <% count = length(@identities) %>
      <%= for {identity, index} <- Enum.with_index(@identities) do %>
        {actor_separator(index, count)}<.link
          navigate={Path.to(@scope, identity)}
          class="clickable"
        >{MemberProfile.label(identity)}</.link>
      <% end %>
    </strong>
    """
  end

  defp actor_separator(0, _count), do: ""
  defp actor_separator(index, count) when index == count - 1, do: " and "
  defp actor_separator(_index, _count), do: ", "

  attr :path, :string, default: nil
  attr :label, :string, required: true

  defp target(assigns) do
    ~H"""
    <.link :if={@path} navigate={@path} class="clickable font-medium">{@label}</.link>
    <span :if={!@path}>{@label}</span>
    """
  end

  defp target_path(scope, %{target: %Membership{status: :active, slug: slug} = target})
       when is_binary(slug),
       do: Path.to(scope, target)

  defp target_path(_scope, %{target: %Membership{}}), do: nil

  defp target_path(scope, %{target: target, revision: number}) when is_integer(number),
    do: Path.to(scope, target, number)

  defp target_path(scope, %{target: target}), do: Path.to(scope, target)

  defp target_label(%Membership{} = target), do: target |> Membership.label()
  defp target_label(%{name: name}), do: name

  defp verb(:created), do: "created"
  defp verb(:updated), do: "updated"
  defp verb(:restored), do: "restored a version of"
  defp verb(:invited), do: "invited"
end
