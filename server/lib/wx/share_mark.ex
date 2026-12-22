defmodule Wx.ShareMark do
  @moduledoc """
  Who a list or a shared folder is shared with, besides you: the mark on its
  row in the sidebar. WxCore's `ShareMark` passes the same cases
  (fixtures/share_mark.json).
  """
  import Ecto.Query
  alias Wx.{FolderMembership, ListMembership, Repo, User}

  @doc """
  `:people`, `:agents` or `:both` by id, for these lists and shared folders. A
  list only you are in isn't there; a shared folder with no one else shows the
  person. Your own agents count.
  """
  def marks(%User{} = user, list_ids, folder_ids) do
    lists = ListMembership |> where([m], m.list_id in ^list_ids) |> group_by([m], m.list_id) |> select([m], %{id: m.list_id}) |> counted(user)
    folders = FolderMembership |> where([m], m.shared_folder_id in ^folder_ids) |> group_by([m], m.shared_folder_id) |> select([m], %{id: m.shared_folder_id}) |> counted(user)

    for {rows, none} <- [{lists, nil}, {folders, :people}], r <- rows, mark = mark(r.people > 0, r.agents > 0) || none, into: %{}, do: {r.id, mark}
  end

  defp counted(query, user) do
    query
    |> join(:left, [m], u in User, on: u.id == m.user_id)
    |> where([m], m.status == "accepted" and is_nil(m.deleted_at))
    |> select_merge([m, u], %{
      people: filter(count(m.id), m.user_id != ^user.id and (is_nil(u.kind) or u.kind != "agent")),
      agents: filter(count(m.id), m.user_id != ^user.id and u.kind == "agent")
    })
    |> Repo.all()
  end

  defp mark(true, true), do: :both
  defp mark(true, false), do: :people
  defp mark(false, true), do: :agents
  defp mark(false, false), do: nil

  @doc "The mark's drawing (assets/icons), 16 high."
  def icon(:people), do: "icon-person-crop-circle-16"
  def icon(:agents), do: "icon-agents-outline-16"
  def icon(:both), do: "icon-person-agents-16"

  def label(:people), do: "Shared with people"
  def label(:agents), do: "Shared with agents"
  def label(:both), do: "Shared with people and agents"
end
