defmodule Lex.Wiki.Page.Links.Lexical do
  @moduledoc false

  def target_ids(%{"root" => root}), do: collect_links(root, MapSet.new())
  def target_ids(_state), do: MapSet.new()

  defp collect_links(%{"type" => "wiki-link", "pageId" => id}, links)
       when is_binary(id) and byte_size(id) == 36 do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> MapSet.put(links, id)
      :error -> links
    end
  end

  defp collect_links(node, links) when is_map(node) do
    links = collect_links(node["children"], links)

    case node["$slots"] do
      slots when is_map(slots) -> collect_links(Map.values(slots), links)
      _ -> links
    end
  end

  defp collect_links(nodes, links) when is_list(nodes),
    do: Enum.reduce(nodes, links, &collect_links/2)

  defp collect_links(_node, links), do: links
end
