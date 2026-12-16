defmodule Wx.StorageTest do
  # Changes where storage is for a moment: not async.
  use Wx.DataCase, async: false
  import Wx.SyncHelpers
  alias Wx.Api.Router

  setup do
    s3 = Application.get_env(:ex_aws, :s3)
    storage = Application.get_env(:wxnderlist, Wx.Storage)

    on_exit(fn ->
      if s3, do: Application.put_env(:ex_aws, :s3, s3), else: Application.delete_env(:ex_aws, :s3)
      Application.put_env(:wxnderlist, Wx.Storage, storage)
    end)

    Application.put_env(:wxnderlist, Wx.Storage, Keyword.put(storage, :check_running, true))
    ann = user!("ann")
    {:ok, ann: ann, task: task!(ann, list!(ann, "Trip"), "Book it")}
  end

  test "attaching a file or a picture says when development's storage isn't running, and works again once it is", %{ann: ann, task: task} do
    {:ok, listener} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, port} = :inet.port(listener)
    Application.put_env(:ex_aws, :s3, scheme: "http://", host: "127.0.0.1", port: port)
    file = %{"id" => Wx.UUIDv7.generate(), "task_id" => task.id, "name" => "a.txt", "content_type" => "text/plain", "byte_size" => 5}
    picture = %{"content_type" => "image/png", "byte_size" => 5}

    :gen_tcp.close(listener)
    assert {:error, 503, %{error: "storage_not_running", message: message}} = Router.request("POST", "files", file, ann)
    assert message =~ "bin/storage start"
    assert {:error, 503, %{error: "storage_not_running"}} = Router.request("POST", "users/#{ann.id}/avatar", picture, ann)
    refute Repo.get(Wx.Attachment, file["id"])

    {:ok, listener} = :gen_tcp.listen(port, ip: {127, 0, 0, 1}, reuseaddr: true)
    assert {:ok, %{upload_url: _}} = Router.request("POST", "files", file, ann)
    assert {:ok, %{upload_url: _}} = Router.request("POST", "users/#{ann.id}/avatar", picture, ann)
    :gen_tcp.close(listener)
  end
end
