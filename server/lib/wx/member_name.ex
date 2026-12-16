defmodule Wx.MemberName do
  @moduledoc """
  A member's name as every client draws it (WxCore's MemberName): the name, then for an
  agent whose it is (its owner's first name) in a dimmer font: "Claude for Wx" + dim
  "Ann". The cases are in fixtures/member-names.json.

    * `owner`: after the name, dimmer; nil for a person, an agent whose owner isn't known,
      or one whose name already names its owner ("Claude (Ann)", "Ann's Claude").
    * `plain`: one line where nothing can be dimmer (a title attribute): "Claude for Wx (Ann)".
    * `spoken`: what aria-label says: "Claude for Wx, Ann's agent".
  """

  def of(name, agent?, owner_name) do
    name = String.trim(name || "")

    case {agent?, first_name(owner_name)} do
      {false, _} ->
        %{name: name, owner: nil, plain: name, spoken: name}

      {true, nil} ->
        %{name: name, owner: nil, plain: name, spoken: "#{name}, an agent"}

      {true, first} ->
        words = name |> String.downcase() |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true)
        owner = if String.downcase(first) in words, do: nil, else: first
        %{name: name, owner: owner, plain: if(owner, do: "#{name} (#{owner})", else: name), spoken: "#{name}, #{first}'s agent"}
    end
  end

  @doc "A member's name from the users by id (agents' owners among them); nil when unknown."
  def for_user(users, id) do
    case id && users[id] do
      %{} = user ->
        agent? = Map.get(user, :kind) == "agent"
        owner = agent? && Map.get(user, :owner_id) && users[user.owner_id]
        of(user.name, agent?, owner && owner.name)

      _ ->
        nil
    end
  end

  defp first_name(name) when is_binary(name), do: name |> String.split(~r/\s+/u, trim: true) |> List.first()
  defp first_name(_), do: nil
end
