defmodule Wx.UploadSweeper do
  @moduledoc """
  Every hour, clears away uploads that were never finished: files still
  `pending` two days after they were made. The row is deleted like any file
  (so every device forgets it), and its bytes go.
  """

  use Oban.Worker, queue: :default, max_attempts: 3
  import Ecto.Query
  alias Wx.Repo

  @hours 48
  @batch 500

  @impl true
  def perform(_job) do
    files(DateTime.add(DateTime.utc_now(), -@hours * 3600))
    :ok
  end

  defp files(before) do
    for file <- Repo.all(from f in Wx.Attachment, where: f.state == "pending" and is_nil(f.deleted_at) and f.created_at < ^before, limit: @batch),
        uploader = Repo.get(Wx.User, file.uploader_id) do
      # The usual delete: locks, bumps and live updates like anyone's. Someone who has lost
      # access can't delete it, so then it's deleted as the list's owner would.
      case Enum.find_value([uploader | owners(file.list_id)], fn user ->
             with {:ok, _} <- Wx.Api.Router.call("DELETE", "files/#{file.id}", %{"revision" => file.revision}, user), do: true, else: (_ -> nil)
           end) do
        # The row stays 30 days, then Wx.DeletedAtSweeper deletes both: bytes that can't go now go then.
        true -> Wx.Storage.delete(file.storage_key)
        nil -> :ok
      end
    end
  end

  defp owners(list_id) do
    Repo.all(from u in Wx.User, join: m in Wx.ListMembership, on: m.user_id == u.id,
      where: m.list_id == ^list_id and m.role == "owner" and m.status == "accepted" and is_nil(m.deleted_at))
  end
end
