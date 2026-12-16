defmodule Wx.AgentColors do
  @moduledoc """
  An agent's colour: people stay round, an
  agent is a rounded hexagon in its colour with two eyes. The colour is a key
  stored on the agent (`users.agent_color`, synced like its name) and shaded
  per theme. Its owner picks it in Settings ▸ Agents; a new agent gets the one
  used least among the agents its owner sees. An agent with none is drawn in one from its id. fixtures/agent-avatar.json holds
  the cases, shared with WxCore's `AgentColor` and assets/js/agent_avatar.js.
  """

  import Ecto.Query
  alias Wx.{Repo, User}

  @order ~w(violet amber teal coral blue pink)
  @light %{"violet" => "#8968DF", "amber" => "#CC841D", "teal" => "#28998A", "coral" => "#DB5D48", "blue" => "#4989D5", "pink" => "#CF5999"}
  @dark %{"violet" => "#A792F2", "amber" => "#E3A54A", "teal" => "#52C2B1", "coral" => "#F08672", "blue" => "#7FB0EE", "pink" => "#EB8CC0"}

  @hexagon "M18.66 13q0 2-1.73 3l-5.2 3q-1.73 1-3.46 0l-5.2-3q-1.73-1-1.73-3l0-6q0-2 1.73-3l5.2-3q1.73-1 3.46 0l5.2 3q1.73 1 1.73 3z"

  def order, do: @order
  def light, do: Map.put(@light, "eyes", "#FFFFFF")
  def dark, do: Map.put(@dark, "eyes", "#1D2320")
  def hexagon, do: @hexagon
  def valid?(key), do: key in @order
  def name(key), do: String.capitalize(key)

  @doc "The agent's colour key: its own, or one from its id."
  def of(%{agent_color: key, id: id}), do: if(valid?(key), do: key, else: fallback(id))

  def fallback(id) when is_binary(id), do: Enum.at(@order, rem(fnv1a(id), length(@order)))

  @doc "The colour used least in `used`, the first in order on a tie."
  def next(used) do
    counts = Enum.frequencies(used)
    Enum.min_by(@order, &Map.get(counts, &1, 0))
  end

  @doc "The colour for a new agent of `owner`'s: the least used among their own agents and the agents on their lists."
  def next_for(%User{id: owner_id}) do
    lists = from m in Wx.ListMembership, where: m.user_id == ^owner_id and m.status == "accepted" and is_nil(m.deleted_at), select: m.list_id
    on_lists = from m in Wx.ListMembership, where: m.list_id in subquery(lists) and is_nil(m.deleted_at), select: m.user_id

    from(u in User,
      where: u.kind == "agent" and is_nil(u.deleted_at) and (u.owner_id == ^owner_id or u.id in subquery(on_lists)),
      select: %{id: u.id, agent_color: u.agent_color}
    )
    |> Repo.all()
    |> Enum.map(&of/1)
    |> next()
  end

  # FNV-1a, 64 bits: WxCore's StableHash.fnv1a, so every client picks the same.
  defp fnv1a(s) do
    for <<byte <- s>>, reduce: 0xCBF29CE484222325 do
      hash -> Bitwise.band(Bitwise.bxor(hash, byte) * 0x100000001B3, 0xFFFFFFFFFFFFFFFF)
    end
  end

  @doc """
  The eyes still, as SVG rect attributes on the 20-unit grid: two upright strokes (queued,
  or no status) or two dots (working). The page draws these; assets/js/agent_avatar.js moves them.
  """
  def still_eyes("working"), do: [rect(7.35, 10, 1.3, 1.3, 1.3), rect(12.65, 10, 1.3, 1.3, 1.3)]
  def still_eyes(_), do: [rect(7.35, 9.55, 0.95, 1.9, 0.95), rect(12.65, 9.55, 0.95, 1.9, 0.95)]

  defp rect(cx, cy, hw, hh, r), do: %{x: fmt(cx - hw), y: fmt(cy - hh), width: fmt(hw * 2), height: fmt(hh * 2), rx: fmt(r)}
  defp fmt(n), do: :erlang.float_to_binary(n * 1.0, decimals: 3)

  @doc "\"Sam's Claude, working\", \"Waiting for Sam's Claude\": whose agent, its name, its status (nil: none). Fixture: labels."
  def label(agent, owner, status) do
    first = owner && owner |> String.split(" ", trim: true) |> List.first()

    name =
      if first && first != "" && !String.starts_with?(String.downcase(agent), String.downcase(first)),
        do: "#{first}'s #{agent}",
        else: agent

    case status do
      "queued" -> "Waiting for #{name}"
      nil -> name
      status -> "#{name}, #{status}"
    end
  end
end
