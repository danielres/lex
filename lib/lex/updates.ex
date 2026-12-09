defmodule Lex.Updates do
  require Ash.Query

  alias Lex.Accounts.Membership
  alias Lex.Topics.Topic
  alias Lex.Wiki.Page
  alias Lex.Wiki.PageRevision
  alias Lex.Wiki.PageRevisionContributor

  @candidate_limit 100

  @sources [
    {Page.Version, %{create: :created, rename: :renamed}},
    {Topic.Version, %{create: :created, rename: :renamed}},
    {Membership.Version, %{invite: :invited, accept: :joined}}
  ]

  def recent(scope, now \\ DateTime.utc_now()) do
    cutoff = DateTime.add(now, -30, :day)

    versions = Enum.flat_map(@sources, &read_versions(&1, scope, cutoff))
    revisions = read_revisions(scope, cutoff)

    (versions ++ revisions)
    |> Enum.group_by(&{&1.target.__struct__, &1.target.id})
    |> Enum.flat_map(fn {_id, entries} ->
      entries
      |> Enum.sort_by(&order/1)
      |> Enum.reduce([], &group/2)
    end)
    |> Enum.reject(&(&1.kind == :renamed and &1.before == &1.after))
    |> Enum.sort_by(&order/1, :desc)
    |> Enum.take(20)
    |> Enum.map(&Map.put(&1, :credited_membership_ids, credited_membership_ids(&1)))
  end

  defp read_versions({resource, actions}, scope, cutoff) do
    names = Map.keys(actions)

    resource
    |> Ash.Query.filter(version_inserted_at >= ^cutoff and version_action_name in ^names)
    |> Ash.Query.sort(version_inserted_at: :desc, id: :desc)
    |> Ash.Query.limit(@candidate_limit)
    |> Ash.Query.load(version_source_load(resource))
    |> Ash.read!(scope: scope)
    |> Enum.flat_map(fn
      %{version_source: nil} ->
        []

      version ->
        kind = Map.fetch!(actions, version.version_action_name)
        change = Map.get(version.changes || %{}, "name", %{})

        if (kind == :renamed and not match?(%{"from" => _, "to" => _}, change)) or
             (kind == :created and is_struct(version.version_source, Page) and
                get_in(version.changes || %{}, ["slug", "to"]) == "home") do
          []
        else
          [
            entry(
              version.id,
              kind,
              version.version_source,
              version.actor_membership_id,
              version.version_inserted_at,
              before: change["from"],
              after: change["to"]
            )
          ]
        end
    end)
  end

  defp version_source_load(Membership.Version), do: [version_source: :invited_name]
  defp version_source_load(_resource), do: [:version_source]

  defp read_revisions(scope, cutoff) do
    revisions =
      PageRevision
      |> Ash.Query.filter(
        inserted_at >= ^cutoff and is_nil(page.topic_id) and is_nil(page.membership_id)
      )
      |> Ash.Query.sort(inserted_at: :desc, id: :desc)
      |> Ash.Query.limit(@candidate_limit)
      |> Ash.Query.select([
        :page_id,
        :saved_by_membership_id,
        :inserted_at,
        :number,
        :restored_from_revision_id
      ])
      |> Ash.Query.load(:page)
      |> Ash.read!(scope: scope)

    contributor_membership_ids =
      PageRevisionContributor.membership_ids_by_revision(scope, Enum.map(revisions, & &1.id))

    revisions
    |> Enum.flat_map(fn
      %{page: nil} ->
        []

      revision ->
        kind = if revision.restored_from_revision_id, do: :restored, else: :updated

        [
          entry(
            revision.id,
            kind,
            revision.page,
            revision.saved_by_membership_id,
            revision.inserted_at,
            revision: revision.number,
            contributor_membership_ids: Map.get(contributor_membership_ids, revision.id, [])
          )
        ]
    end)
  end

  defp entry(id, kind, target, actor_membership_id, at, details) do
    %{
      id: id,
      kind: kind,
      target: target,
      actor_membership_id: actor_membership_id,
      contributor_membership_ids: details[:contributor_membership_ids] || [],
      started_at: at,
      at: at,
      before: details[:before],
      after: details[:after],
      revision: details[:revision]
    }
  end

  defp order(entry), do: {DateTime.to_unix(entry.at, :microsecond), entry.id}

  defp group(entry, [previous | rest] = entries) do
    same_burst? =
      entry.actor_membership_id != nil and
        entry.actor_membership_id == previous.actor_membership_id and
        DateTime.diff(entry.at, previous.started_at, :microsecond) <= 600_000_000

    cond do
      same_burst? and previous.kind == :created and entry.kind == :updated and
        entry.revision == 1 and
          Enum.all?(entry.contributor_membership_ids, &(&1 == entry.actor_membership_id)) ->
        [%{previous | at: entry.at} | rest]

      same_burst? and entry.kind == previous.kind and entry.kind in [:renamed, :updated] ->
        grouped = %{
          previous
          | at: entry.at,
            after: entry.after,
            revision: entry.revision,
            contributor_membership_ids:
              Enum.uniq(previous.contributor_membership_ids ++ entry.contributor_membership_ids)
        }

        [grouped | rest]

      true ->
        [entry | entries]
    end
  end

  defp group(entry, []), do: [entry]

  defp credited_membership_ids(%{kind: :joined, target: %Membership{id: id}}),
    do: [id]

  defp credited_membership_ids(%{kind: :updated, contributor_membership_ids: [_ | _] = ids}),
    do: ids

  defp credited_membership_ids(entry), do: List.wrap(entry.actor_membership_id)
end
